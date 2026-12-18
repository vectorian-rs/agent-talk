defmodule AgentTalk.Checkout do
  @moduledoc "Worktree identity and read-only access to reviewed Git objects."
  alias AgentTalk.{Config, Plan, Prompts, TaskDefinition}

  def discover do
    root = root!(File.cwd!())
    path = Path.join(root, "agent-talk.toml")
    %{type: :regular, size: size} = File.lstat!(path)
    true = size <= 4096
    {:ok, %{project_id: identity!(File.read!(path)), root_digest: Prompts.hash(root)}}
  rescue
    _ -> :error
  end

  # Accept just the documented single TOML assignment, never project policy.
  defp identity!(text) do
    [_, id] = Regex.run(~r/\A[ \t\r\n]*project_id[ \t]*=[ \t]*"([^"\n]+)"[ \t\r\n]*\z/, text)
    true = Plan.label?(id)
    id
  end

  def registered(config, id, digest) do
    with %{directory: dir} = project <- config.projects[id],
         true <- Config.canonical_dir?(dir, :project) and Prompts.hash(dir) == digest,
         ^dir <- root!(dir) do
      {:ok, project}
    else
      _ -> :error
    end
  rescue
    _ -> :error
  end

  def review(id, project, catalog) do
    {plan, _} = resolve!(id, project, catalog, hd(project.plan["tasks"]))
    {:ok, plan}
  rescue
    _ -> :error
  end

  def resolve!(id, %{directory: dir, plan: plan} = project, catalog, task_id) do
    commit = plan["commit"]
    "commit\n" = git!(dir, ["cat-file", "-t", commit])
    tree = tree!(dir, commit)
    ^id = identity!(file!(dir, tree, "agent-talk.toml"))
    spec = file!(dir, tree, ".agent-talk/specs/#{plan["spec"]}.md")
    true = String.valid?(spec) and String.trim(spec) != ""

    tasks =
      for id <- plan["tasks"] do
        %{"id" => ^id} = Prompts.decode_unique!(file!(dir, tree, ".agent-talk/tasks/#{id}.json"))
      end

    pack = TaskDefinition.preview!(catalog, project.guidance, tasks, task_id)

    tree =
      Map.reject(tree, fn {path, _} ->
        String.starts_with?(String.downcase(path), ".agent-talk/tasks/")
      end)

    for task <- tasks, path <- task["task_description"]["context"] || [] do
      true = Map.has_key?(tree, path)
    end

    graph = Enum.map(tasks, &Map.take(&1, ~w(id depends_on)))

    settings =
      Prompts.hash(
        :erlang.term_to_binary({project.guidance, catalog.config_digest}, [:deterministic])
      )

    {%{"commit" => commit, "spec" => plan["spec"], "tasks" => graph, "settings" => settings},
     Map.merge(pack, %{
       tree: tree,
       spec: spec,
       definition: Enum.find(tasks, &(&1["id"] == task_id))
     })}
  end

  def file!(dir, tree, path) do
    {oid, _, size} = Map.fetch!(tree, path)
    true = size <= 65_536
    git!(dir, ["cat-file", "blob", oid])
  end

  defp root!(dir),
    do: git!(dir, ["rev-parse", "--show-toplevel"]) |> String.replace_suffix("\n", "")

  defp tree!(dir, commit) do
    entries = git!(dir, ["ls-tree", "-rlz", commit]) |> String.split(<<0>>, trim: true)

    tree =
      for entry <- entries, into: %{} do
        [meta, path] = :binary.split(entry, "\t")
        [mode, "blob", oid, size] = String.split(meta)
        true = mode in ["100644", "100755"]

        true =
          String.valid?(path) and Path.type(path) == :relative and
            not Enum.any?(Path.split(path), &(&1 in [".", ".."]))

        {path, {oid, mode, String.to_integer(size)}}
      end

    true = Enum.sum(for {_, {_, _, size}} <- tree, do: size) <= 64 * 1024 * 1024

    tree
  end

  def snapshot(job, run) do
    path =
      Path.join(System.tmp_dir!(), "agent-talk-" <> Base.encode16(:crypto.strong_rand_bytes(16)))

    File.mkdir!(path)

    try do
      File.chmod!(path, 0o700)

      for {name, {oid, mode, _}} <- job.tree do
        target = Path.join(path, name)
        File.mkdir_p!(Path.dirname(target))
        File.write!(target, git!(job.directory, ["cat-file", "blob", oid]), [:exclusive])
        if mode == "100755", do: File.chmod!(target, 0o700)
      end

      run.(%{job | directory: root_path(path)})
    after
      File.rm_rf(path)
    end
  end

  defp root_path(path) do
    {abs, 0} = System.cmd("/bin/pwd", ["-P"], cd: path)
    String.replace_suffix(abs, "\n", "")
  end

  defp git!(dir, args) do
    env = for key <- Map.keys(System.get_env()), String.starts_with?(key, "GIT_"), do: {key, nil}

    {bytes, 0} =
      System.cmd("git", ["--no-replace-objects", "--literal-pathspecs" | args],
        cd: dir,
        env: env,
        stderr_to_stdout: true
      )

    bytes
  end
end
