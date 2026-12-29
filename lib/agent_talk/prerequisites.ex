defmodule AgentTalk.Prerequisites do
  alias AgentTalk.{History, Plan}

  def status(_, _, _, [], _), do: []

  def status(store, tree, spec, ids, plans) do
    head = String.trim(git(tree, ~w(rev-parse --verify HEAD)) || "")

    for id <- ids do
      {_, bytes} = Map.fetch!(plans, id)
      hash = hash(bytes)
      evidence = History.completion(store, spec, id, hash)
      reason = blocked(tree, head, evidence)
      %{id: id, hash: hash, head: head, evidence: evidence, reason: reason}
    end
  end

  defp blocked(_, "", _), do: "No local HEAD available."
  defp blocked(_, _, nil), do: "Completion not recorded for this plan version."

  defp blocked(tree, head, [sha, _]) do
    unless reachable?(tree, head, sha), do: "Recorded commit unavailable or not in HEAD history."
  end

  def confirm!(root, spec, plan, id, reviewed_hash, sha) do
    History.exclusive(root, fn ->
      preview = Plan.preview!(root, spec, plan)

      item =
        Enum.find(preview.prerequisites, &(&1.id == id)) ||
          raise(ArgumentError, "Not a direct prerequisite")

      unless reviewed_hash == item.hash,
        do: raise(ArgumentError, "Prerequisite plan changed. Preview again before confirming.")

      unless reachable?(root, item.head, sha),
        do: raise(ArgumentError, "Expected a full commit in HEAD history")

      verify_plan!(root, spec, sha, item)
      History.record_completion!(root, spec, id, item.hash, sha)
    end)
  end

  defp hash(bytes), do: :crypto.hash(:sha256, bytes) |> Base.encode16(case: :lower)

  defp reachable?(tree, head, sha) do
    byte_size(head) in [40, 64] and byte_size(sha) == byte_size(head) and
      Regex.match?(~r/\A[0-9a-f]+\z/, sha) and
      git(tree, ["cat-file", "-t", sha]) == "commit\n" and
      git(tree, ["merge-base", "--is-ancestor", sha, head]) == ""
  end

  # Resolve by stable ID in the historical spec, even if the filename changed.
  defp verify_plan!(root, spec, sha, item) do
    prefix =
      git(root, ~w(rev-parse --show-prefix)) || raise(ArgumentError, "Cannot locate worktree")

    path = String.trim_trailing(prefix, "\n")
    entries = git(root, ["ls-tree", "-z", sha <> ":" <> path <> Plan.directory(spec)])

    hashes =
      for entry <- String.split(entries || "", <<0>>, trim: true),
          String.ends_with?(entry, ".toml"),
          {id, hash} = historical_plan!(root, entry),
          id == item.id,
          do: hash

    unless hashes == [item.hash],
      do: raise(ArgumentError, "Expected one matching prerequisite plan at that commit")
  end

  defp historical_plan!(root, entry) do
    with ["100" <> _, "blob", oid, _] <- String.split(entry, [" ", "\t"], parts: 4),
         bytes when is_binary(bytes) <- git(root, ["cat-file", "blob", oid]),
         {:ok, %{"plan" => %{"id" => id}}} when is_binary(id) <- TomlElixir.decode(bytes) do
      {id, hash(bytes)}
    else
      _ -> raise ArgumentError, "Invalid historical plan"
    end
  end

  defp git(root, args) do
    case System.cmd("git", ["--no-replace-objects" | args],
           cd: root,
           stderr_to_stdout: true,
           env: [{"GIT_NO_LAZY_FETCH", "1"}]
         ) do
      {out, 0} -> out
      _ -> nil
    end
  rescue
    ErlangError -> nil
  end
end
