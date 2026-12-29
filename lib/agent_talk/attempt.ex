defmodule AgentTalk.Attempt do
  alias AgentTalk.{Content, History, Input, Measurements, Pi, Plan}

  def blocked(preview, id) do
    task = preview.tasks[id]

    cond do
      task["executor"] != "agent" ->
        "Select an agent task."

      task["recovery"] ->
        "Recovery only."

      preview.plan["blocked_by"] != [] ->
        "Resolve plan blockers first."

      task["depends_on"] != [] or Enum.any?(preview.prerequisites, & &1.reason) ->
        "Prerequisite completion cannot be confirmed."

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
        id,
        input.sha256,
        input.manifest
      ])

    :crypto.hash(:sha256, bytes) |> Base.encode16(case: :lower)
  end

  def run!(root, spec, plan, id, approved, opts \\ []) do
    tree = Keyword.get(opts, :worktree, root)

    History.exclusive(tree, fn ->
      preview = Plan.preview!(tree, spec, plan, root)
      if reason = blocked(preview, id), do: raise(ArgumentError, reason)
      input = Input.assemble!(preview, id, opts)

      unless digest(preview, id, input) == approved,
        do: raise(ArgumentError, "Input or revision changed. Preview again.")

      snapshot = Map.merge(preview, %{project: Path.expand(root), id: plan})

      run =
        if opts[:run],
          do: History.confirm_plan!(root, opts[:run], snapshot),
          else: History.start_plan!(root, snapshot)

      task = preview.tasks[id]
      workflow = task["workflow"]
      name = String.replace_prefix(id, workflow <> ".", "")

      History.record_plan!(root, run, workflow, name, evidence(preview.root, input, opts), fn ->
        execute(preview.root, task, input.markdown)
      end)
    end)
  end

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

  defp execute(tree, task, markdown) do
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
