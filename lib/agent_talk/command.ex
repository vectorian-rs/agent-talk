defmodule AgentTalk.Command do
  alias AgentTalk.{History, Measurements, Plan}

  def run!(root, workflow, name) do
    History.exclusive(root, fn ->
      {definition, task} = Plan.command!(root, workflow, name)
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

    # Restrict configuration to the approved mise.toml, not local overrides.
    opts = [
      cd: root,
      stderr: :merge,
      timeout: deadline - System.monotonic_time(:millisecond),
      env: [{~c"MISE_OVERRIDE_CONFIG_FILENAMES", ~c"mise.toml"}]
    ]

    {status, chunks} = AgentTalk.Exec.run(exe, args, opts, [], &[&2, &1])
    output = IO.iodata_to_binary(chunks)

    case status do
      {:exit, code} -> {"completed", code, nil, output}
      :timeout -> {"timed out", nil, "Task timed out", output}
      {:error, reason} -> {"failed to execute", nil, reason, output}
    end
  rescue
    error -> {"failed to execute", nil, Exception.message(error), ""}
  end
end
