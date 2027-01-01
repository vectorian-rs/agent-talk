defmodule AgentTalk.Attempt do
  alias AgentTalk.{Command, Content, History, Input, Measurements, Harness.Pi, Plan, Runs}

  def blocked(preview, id) do
    task = preview.tasks[id]
    progress = preview[:progress]

    cond do
      is_nil(task) ->
        "Unknown task."

      progress && progress.next != id ->
        "Not the next task in this workflow."

      task["recovery"] ->
        "Recovery only."

      preview.plan["blocked_by"] != [] ->
        "Resolve plan blockers first."

      is_nil(progress) and task["depends_on"] != [] ->
        "Prerequisite tasks: " <> Enum.join(task["depends_on"], ", ")

      Enum.any?(preview.prerequisites, & &1.reason) ->
        "Prerequisite completion cannot be confirmed."

      task["executor"] == "command" ->
        nil

      task["harness"] != "pi" or task["effort"] not in ~w(off minimal low medium high xhigh max) or
          not valid_model?(task["model"]) ->
        "Invalid Pi settings."

      true ->
        nil
    end
  end

  defp valid_model?(model), do: is_binary(model) and Regex.match?(~r/\A[\w][\w.\/-]*\z/, model)

  def digest(preview, id, input) do
    bytes =
      Content.definition([
        preview.root,
        preview.spec,
        preview.revision,
        preview.prerequisites,
        preview.files,
        preview.workflows,
        if(preview[:progress], do: [id, preview.progress.run, preview.progress.last], else: id),
        input && input.sha256,
        input && input.manifest
      ])

    :crypto.hash(:sha256, bytes) |> Base.encode16(case: :lower)
  end

  def run!(root, spec, plan, id, approved, opts \\ []) do
    tree = Keyword.get(opts, :worktree, root)
    started = opts[:started]

    History.exclusive(tree, fn ->
      preview = Plan.resolve!(tree, spec, plan, root) |> Runs.attach!(opts[:plan_run])
      if reason = blocked(preview, id), do: raise(ArgumentError, reason)
      task = preview.tasks[id]
      opts = options(preview, task, opts)
      input = if task["executor"] == "agent", do: Input.assemble!(preview, id, opts)

      unless digest(preview, id, input) == approved,
        do: raise(ArgumentError, "Input or revision changed. Preview again.")

      run = plan_run(root, preview, opts[:run])
      workflow = task["workflow"]
      name = String.replace_prefix(id, workflow <> ".", "")

      History.record_plan!(
        root,
        run,
        workflow,
        name,
        evidence(preview.root, input, opts),
        started,
        fn ->
          execute(preview.root, task, input)
        end
      )
    end)
  end

  defp options(%{progress: progress}, task, _), do: Runs.options(progress, task)
  defp options(_, _, opts), do: opts

  defp plan_run(_, %{progress: progress}, _), do: progress.run

  defp plan_run(root, preview, run) do
    snapshot = Map.merge(preview, %{project: Path.expand(root), id: preview.plan["id"]})

    if run,
      do: History.confirm_plan!(root, run, snapshot),
      else: History.start_plan!(root, snapshot)
  end

  defp evidence(tree, nil, opts),
    do: %{worktree: tree, trigger: opts[:trigger], feedback: opts[:feedback]}

  defp evidence(tree, input, opts) do
    prompts =
      for part <- input.manifest,
          part.kind in ["Primary prompt", "Additional prompt"],
          do: binary_part(input.markdown, part.offset, part.length)

    %{
      worktree: tree,
      assembled: input.markdown,
      manifest: Content.definition(input.manifest),
      prompts: prompts,
      feedback: opts[:feedback],
      trigger: opts[:trigger]
    }
  end

  defp execute(tree, task, nil), do: Command.execute(tree, task)

  defp execute(tree, task, %{markdown: markdown}) do
    before = Measurements.working_files!(tree)
    result = Pi.run(tree, task, markdown)
    measure(result, tree, before, task["write_paths"])
  rescue
    error in [File.Error, ArgumentError] ->
      %{
        status: "failed to execute",
        verdict: "ERR",
        reason: "Scope unavailable: #{Exception.message(error)}"
      }
  end

  defp measure(result, tree, before, scope) do
    {changes, diff, violations} =
      Measurements.report(before, Measurements.working_files!(tree), scope)

    result = Map.merge(result, %{changes: changes, diff: diff})

    if violations == [],
      do: result,
      else: reject(result, "Outside write scope: " <> Enum.join(violations, ", "))
  rescue
    error in [File.Error, ArgumentError] ->
      reject(result, "Scope unavailable: #{Exception.message(error)}")
  end

  defp reject(result, reason),
    do:
      Map.merge(result, %{
        verdict: "ERR",
        reason: Enum.join(Enum.reject([result[:reason], reason], &is_nil/1), " · ")
      })
end
