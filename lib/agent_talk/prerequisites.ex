defmodule AgentTalk.Prerequisites do
  alias AgentTalk.{Completion, History, Plan}

  defdelegate status(store, tree, spec, ids, plans), to: Completion

  def confirm!(root, spec, plan, id, reviewed_hash, sha) do
    History.exclusive(root, fn ->
      resolved = Plan.resolve!(root, spec, plan, root)

      item =
        Enum.find(resolved.prerequisites, &(&1.id == id)) ||
          raise(ArgumentError, "Not a direct prerequisite")

      unless reviewed_hash == item.hash,
        do: raise(ArgumentError, "Prerequisite plan changed. Preview again before confirming.")

      Completion.verify!(root, Plan.directory(spec), sha, item)
      History.record_completion!(root, spec, id, item.hash, sha)
    end)
  end
end
