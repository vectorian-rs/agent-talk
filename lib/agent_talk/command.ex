defmodule AgentTalk.Command do
  alias AgentTalk.{History, Measurements, Plan}

  def preview(project, workflow, name) do
    resolved = Plan.command!(project, workflow, name)
    digest(project.root, workflow, name, resolved)
  rescue
    # Status is still available in a project without runnable mise tasks.
    _error in [ArgumentError, File.Error] -> nil
  end

  defp digest(root, workflow, name, {definition, task}) do
    dirs =
      case task["command"] do
        ["mise", "-C", dir | _] -> Enum.scan(Path.split(dir), &Path.join(&2, &1))
        _ -> []
      end

    # mise also loads ancestor configurations for component commands.
    files =
      for dir <- ["" | dirs],
          path = Path.join(dir, "mise.toml"),
          File.exists?(Path.join(root, path)),
          do: {path, Plan.input_file!(root, path)}

    selection = {Path.expand(root), workflow, name, definition, task, files}
    bytes = :erlang.term_to_binary(selection, [:deterministic])
    :crypto.hash(:sha256, bytes) |> Base.encode16(case: :lower)
  end

  def run!(root, workflow, name, approval \\ :direct) do
    History.exclusive(root, fn ->
      {definition, task} = resolved = Plan.command!(root, workflow, name)

      unless approval == :direct or approval == digest(root, workflow, name, resolved),
        do: raise(ArgumentError, "Command changed. Reload project status and review again.")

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
