defmodule AgentTalk.Runner do
  @moduledoc "One server-owned command. The registered executable receives literal arguments."
  def run(id, %{tree: _} = job) do
    AgentTalk.Checkout.snapshot(job, &execute(id, &1))
  rescue
    _ -> {"launch_failed", nil}
  end

  def run(id, job), do: execute(id, job)

  defp execute(id, job) do
    Process.flag(:trap_exit, true)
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

    cmd = [profile["executable"] | profile["args"]]

    with true <- AgentTalk.Config.canonical_dir?(job.directory, :project),
         true <- System.find_executable(hd(cmd)) == hd(cmd) do
      launch(id, cmd, opts, job.input, profile["timeout_ms"])
    else
      _ -> {"launch_failed", nil}
    end
  end

  defp launch(id, cmd, opts, input, timeout) do
    case :exec.run_link(cmd, opts) do
      {:ok, pid, os} ->
        timer = Process.send_after(self(), :deadline, timeout)
        AgentTalk.Store.running(id)
        if input != "", do: :exec.send(pid, input)
        :exec.send(pid, :eof)
        result = wait(pid, nil)
        Process.cancel_timer(timer)

        receive do
          {:group_exit, ^os, :ok} -> result
          {:group_exit, ^os, :timeout} -> {"interrupted", nil}
        after
          3000 -> {"interrupted", nil}
        end

      _ ->
        {"launch_failed", nil}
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

      :deadline ->
        :exec.stop(pid)
        wait(pid, "timed_out")
    end
  end
end
