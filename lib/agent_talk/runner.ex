defmodule AgentTalk.Runner do
  @moduledoc "One server-owned command. The registered executable receives literal arguments."
  alias AgentTalk.{Checkout, Config, Pi, Store}

  def run(owner, id, job) do
    Process.flag(:trap_exit, true)
    :erlang.monitor(:process, owner, tag: :owner_down)
    if job[:tree], do: Checkout.snapshot(job, &execute(id, &1)), else: execute(id, job)
  rescue
    _ -> {"launch_failed", nil}
  end

  defp execute(id, job) do
    profile = job.command
    env = for key <- profile["env"], value = System.get_env(key), do: {key, value}

    opts = [
      :stdin,
      :kill_group,
      :notify_group_exit,
      group: 0,
      kill_timeout: 1,
      cd: job.directory,
      env: [:clear | env]
    ]

    exe = profile["executable"]

    if Config.canonical_dir?(job.directory, :project) and System.find_executable(exe) == exe do
      case profile["pi"] do
        nil ->
          launch(id, job, [exe | profile["args"]], opts, {nil, nil})

        pi ->
          collect(pi, fn path, reader ->
            launch(id, job, [exe | args(pi)], [{:stdout, path} | opts], reader)
          end)
      end
    else
      {"launch_failed", nil}
    end
  end

  defp args(pi) do
    tools =
      if pi["tools"] == [], do: ["--no-tools"], else: ["--tools", Enum.join(pi["tools"], ",")]

    ~w(-p --mode json --no-session --no-context-files --no-extensions --no-skills --no-prompt-templates) ++
      ["--provider", pi["provider"], "--model", pi["model"]] ++ tools
  end

  # A private FIFO provides kernel backpressure, not one mailbox message per chunk.
  # The keeper lets either side open first. Closing it after group exit signals EOF.
  defp collect(pi, launch) do
    path =
      Path.join(System.tmp_dir!(), "agent-talk-" <> Base.encode16(:crypto.strong_rand_bytes(16)))

    {_, 0} = System.cmd("mkfifo", ["-m", "600", path], stderr_to_stdout: true)

    try do
      {:ok, keeper} = File.open(path, [:raw, :binary, :read, :write])
      {:ok, file} = File.open(path, [:binary, :read])
      chunks = IO.binstream(file, 16_384)

      reader =
        Task.async(fn ->
          {summary, _answer} = Pi.read(chunks, pi)
          summary
        end)

      {state, code} = launch.(path, {reader.pid, chunks})
      File.close(keeper)

      case Task.yield(reader, 2000) || Task.shutdown(reader, :brutal_kill) do
        {:ok, metrics} -> {state, code, metrics}
        _ -> {state, code, %{"complete" => false}}
      end
    after
      File.rm(path)
    end
  end

  defp launch(id, job, cmd, opts, reader) do
    receive do
      :cancel -> {"cancelled", nil}
      {:owner_down, _, :process, _, _} -> {"interrupted", nil}
      {:EXIT, _, :shutdown} -> {"interrupted", nil}
    after
      0 ->
        case :exec.run_link(cmd, opts) do
          {:ok, pid, os} -> supervise(id, job, pid, os, reader)
          _ -> {"launch_failed", nil}
        end
    end
  end

  defp supervise(id, job, pid, os, reader) do
    timer = Process.send_after(self(), :deadline, job.command["timeout_ms"])
    Store.running(id)
    if job.input != "", do: :exec.send(pid, job.input)
    :exec.send(pid, :eof)
    result = wait(pid, nil, reader)
    Process.cancel_timer(timer)

    receive do
      {:group_exit, ^os, :ok} -> result
      {:group_exit, ^os, :timeout} -> {"interrupted", nil}
    after
      3000 -> {"interrupted", nil}
    end
  end

  defp wait(pid, reason, {reader_pid, chunks} = reader) do
    receive do
      {:EXIT, ^pid, :normal} ->
        {reason || "finished", 0}

      {:EXIT, ^pid, {:exit_status, status}} ->
        code =
          case :exec.status(status) do
            {:status, code} -> code
            {:signal, _, _} -> 128 + Bitwise.band(status, 127)
          end

        {reason || "finished", code}

      {:EXIT, ^pid, _} ->
        {"interrupted", nil}

      {:EXIT, ^reader_pid, _} ->
        # Keep draining if the parser dies while the command is still writing.
        Task.start_link(fn -> Stream.run(chunks) end)
        wait(pid, reason, {nil, nil})

      :deadline when is_nil(reason) ->
        stop(pid, "timed_out", reader)

      :cancel when is_nil(reason) ->
        stop(pid, "cancelled", reader)

      {:owner_down, _, :process, _, _} when is_nil(reason) ->
        stop(pid, "interrupted", reader)

      {:EXIT, _, :shutdown} when is_nil(reason) ->
        stop(pid, "interrupted", reader)
    end
  end

  defp stop(pid, reason, reader) do
    :exec.stop(pid)
    wait(pid, reason, reader)
  end
end
