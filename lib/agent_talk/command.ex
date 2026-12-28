defmodule AgentTalk.Command do
  alias AgentTalk.{History, Measurements, Plan}

  def run!(root, workflow, name) do
    {definition, task} = Plan.command!(root, workflow, name)

    History.exclusive(root, fn ->
      before = Measurements.snapshot(root)

      History.record!(root, workflow, name, definition, task, fn ->
        start = System.monotonic_time(:millisecond)
        deadline = start + task["timeout_seconds"] * 1000
        {status, code, reason, output} = launch(root, task["command"], deadline)
        elapsed = System.monotonic_time(:millisecond) - start
        changes = Measurements.changes(before, Measurements.snapshot(root))
        {status, code, reason, output, elapsed, changes}
      end)
    end)
  end

  defp launch(root, ["mise" | args], deadline) do
    exe = System.find_executable("mise") || raise "mise not found on PATH"

    port =
      Port.open({:spawn_executable, exe}, [
        :binary,
        :exit_status,
        :stderr_to_stdout,
        cd: root,
        # Do not let mise.local.toml or environment-specific files replace the checked task.
        env: [{~c"MISE_OVERRIDE_CONFIG_FILENAMES", ~c"mise.toml"}],
        args: args
      ])

    collect(port, deadline, [])
  rescue
    error -> {"failed to execute", nil, Exception.message(error), ""}
  end

  defp collect(port, deadline, chunks) do
    remaining = deadline - System.monotonic_time(:millisecond)

    if remaining <= 0 do
      stop(port)
      {"timed out", nil, "Task timed out", drain(port, chunks)}
    else
      receive do
        {^port, {:data, data}} -> collect(port, deadline, [chunks, data])
        {^port, {:exit_status, code}} -> {"completed", code, nil, IO.iodata_to_binary(chunks)}
      after
        min(remaining, 4_294_967_295) -> collect(port, deadline, chunks)
      end
    end
  end

  defp drain(port, chunks) do
    receive do
      {^port, {:data, data}} -> drain(port, [chunks, data])
      {^port, {:exit_status, _}} -> IO.iodata_to_binary(chunks)
    after
      500 -> IO.iodata_to_binary(chunks)
    end
  end

  # shortcut: detached processes escape the tree, use OS containment if checks daemonize.
  defp stop(port) do
    if info = Port.info(port, :os_pid) do
      {:os_pid, pid} = info
      {rows, _} = System.cmd("/bin/ps", ~w(-axo pid=,ppid=))

      children =
        rows
        |> String.split("\n", trim: true)
        |> Enum.map(&String.split/1)
        |> Enum.group_by(&List.last/1, &hd/1)

      System.cmd("/bin/kill", ["-KILL" | descendants(children, Integer.to_string(pid))],
        stderr_to_stdout: true
      )
    end
  end

  defp descendants(children, pid) do
    [pid | Enum.flat_map(Map.get(children, pid, []), &descendants(children, &1))]
  end
end
