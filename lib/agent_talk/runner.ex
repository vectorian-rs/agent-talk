defmodule AgentTalk.Runner do
  @moduledoc "Supervise one registered command and its process group."
  alias AgentTalk.{Checkout, Config, Store}
  alias AgentTalk.Runner.{Fifo, Reader}

  def run(owner, id, job) do
    Process.flag(:trap_exit, true)
    :erlang.monitor(:process, owner, tag: :owner_down)
    if job[:tree], do: Checkout.snapshot(job, &execute(id, &1)), else: execute(id, job)
  rescue
    _ -> {"launch_failed", nil}
  end

  defp execute(id, job) do
    profile = job.command
    exe = profile["executable"]
    true = Config.canonical_dir?(job.directory, :project) and System.find_executable(exe) == exe
    env = for key <- profile["env"], value = System.get_env(key), do: {key, value}

    opts = [
      :kill_group,
      :notify_group_exit,
      group: 0,
      kill_timeout: 1,
      cd: job.directory,
      env: [:clear | env]
    ]

    args = if profile["pi"], do: args(profile["pi"]), else: profile["args"]

    # A separate monitor removes the private FIFOs even if the worker is killed.
    dir =
      Path.join(
        System.tmp_dir!(),
        "agent-talk-" <> Base.url_encode64(:crypto.strong_rand_bytes(16))
      )

    File.mkdir!(dir)
    File.chmod!(dir, 0o700)
    worker = self()

    Task.start(fn ->
      ref = Process.monitor(worker)

      receive do
        {:DOWN, ^ref, _, _, _} -> File.rm_rf(dir)
      end
    end)

    receive do
      :cancel -> {"cancelled", nil}
      {:owner_down, _, :process, _, _} -> {"interrupted", nil}
      {:EXIT, _, :shutdown} -> {"interrupted", nil}
    after
      0 ->
        {{state, code}, readers} =
          Fifo.run(
            dir,
            [exe | args],
            opts,
            job,
            &supervise(id, profile["timeout_ms"], &1, &2)
          )

        {state, code, Reader.finish(readers[:stdout]), Reader.finish(readers.stderr)}
    end
  end

  defp args(pi) do
    tools =
      if pi["tools"] == [], do: ["--no-tools"], else: ["--tools", Enum.join(pi["tools"], ",")]

    ~w(-p --mode json --no-session --no-context-files --no-extensions --no-skills --no-prompt-templates) ++
      ["--provider", pi["provider"], "--model", pi["model"]] ++ tools
  end

  defp supervise(id, timeout, pid, os) do
    timer = Process.send_after(self(), :deadline, timeout)
    Store.running(id)
    result = wait(pid, nil)
    Process.cancel_timer(timer)

    receive do
      {:group_exit, ^os, :ok} -> result
      {:group_exit, ^os, :timeout} -> {"interrupted", nil}
    after
      3000 -> {"interrupted", nil}
    end
  end

  defp wait(pid, reason) do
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

      :deadline when is_nil(reason) ->
        stop(pid, "timed_out")

      :cancel when is_nil(reason) ->
        stop(pid, "cancelled")

      {:owner_down, _, :process, _, _} when is_nil(reason) ->
        stop(pid, "interrupted")

      {:EXIT, _, :shutdown} when is_nil(reason) ->
        stop(pid, "interrupted")
    end
  end

  defp stop(pid, reason) do
    :exec.stop(pid)
    wait(pid, reason)
  end
end
