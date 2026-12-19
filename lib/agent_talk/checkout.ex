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

  @doc "Read the current commit and verify its registered project identity without a plan."
  def planning_source(id, %{directory: dir}) do
    ^dir = root!(dir)
    commit = git!(dir, ~w(rev-parse --verify HEAD^{commit})) |> String.trim()
    tree = tree!(dir, commit, ["agent-talk.toml"])
    ^id = identity!(file!(dir, tree, "agent-talk.toml"))
    {:ok, commit}
  rescue
    _ -> :error
  end

  @doc "Check schema-validated draft context against the same Git rules as activation."
  def planning_context(%{directory: dir}, commit, tasks) do
    true = Regex.match?(~r/\A[a-f0-9]{40}(?:[a-f0-9]{24})?\z/, commit)
    paths = context(tasks)
    tree = tree!(dir, commit, paths)
    check_context!(paths, tree)
    :ok
  rescue
    _ -> :error
  end

  def review(id, project, catalog) do
    with {:ok, definition, _, _} <- approved(id, project, catalog), do: {:ok, definition}
  end

  def approved(id, %{directory: dir, plan: plan} = project, catalog) do
    paths = [
      "agent-talk.toml",
      ".agent-talk/specs/#{plan["spec"]}.md"
      | Enum.map(plan["tasks"], &".agent-talk/tasks/#{&1}.json")
    ]

    tree = tree!(dir, plan["commit"], paths)
    {review, tasks, spec} = plan!(id, project, catalog, tree)
    TaskDefinition.validate_set!(catalog, project.guidance, tasks)
    context = context(tasks)
    if context != [], do: check_context!(context, tree!(dir, plan["commit"], context))
    targets = Map.new(tasks, &{&1["id"], &1["target"]})
    {:ok, review, spec, targets}
  rescue
    _ -> :error
  end

  def matches?(definition, status) do
    Map.take(status, ~w(commit settings spec)) == Map.take(definition, ~w(commit settings spec)) and
      definition["tasks"] == Enum.map(status["tasks"], &Map.delete(&1, "attempts"))
  end

  def resolve!(id, project, catalog, task_id) do
    tree = tree!(project.directory, project.plan["commit"], :all)
    {review, tasks, spec} = plan!(id, project, catalog, tree)
    pack = TaskDefinition.preview!(catalog, project.guidance, tasks, task_id)
    check_context!(context(tasks), tree)

    {review,
     Map.merge(pack, %{
       tree: Map.reject(tree, fn {path, _} -> definition?(path) end),
       spec: spec,
       definition: Enum.find(tasks, &(&1["id"] == task_id))
     })}
  end

  defp definition?(path), do: String.starts_with?(String.downcase(path), ".agent-talk/tasks/")

  defp context(tasks),
    do: Enum.flat_map(tasks, &(&1["task_description"]["context"] || [])) |> Enum.uniq()

  defp check_context!(paths, tree) do
    true = Enum.all?(paths, &(not definition?(&1) and Map.has_key?(tree, &1)))
  end

  defp plan!(id, %{directory: dir, plan: plan} = project, catalog, tree) do
    commit = plan["commit"]
    "commit\n" = git!(dir, ["cat-file", "-t", commit])
    ^id = identity!(file!(dir, tree, "agent-talk.toml"))
    spec = file!(dir, tree, ".agent-talk/specs/#{plan["spec"]}.md")
    true = String.valid?(spec) and String.trim(spec) != ""

    tasks =
      for id <- plan["tasks"] do
        %{"id" => ^id} = Prompts.decode_unique!(file!(dir, tree, ".agent-talk/tasks/#{id}.json"))
      end

    graph = Enum.map(tasks, &Map.take(&1, ~w(id depends_on)))

    settings =
      Prompts.hash(
        :erlang.term_to_binary({project.guidance, catalog.config_digest}, [:deterministic])
      )

    {%{"commit" => commit, "spec" => plan["spec"], "tasks" => graph, "settings" => settings},
     tasks, spec}
  end

  def file!(dir, tree, path) do
    {oid, _, size} = Map.fetch!(tree, path)
    true = size <= 65_536
    git!(dir, ["cat-file", "blob", oid])
  end

  defp root!(dir),
    do: git!(dir, ["rev-parse", "--show-toplevel"]) |> String.replace_suffix("\n", "")

  defp tree!(dir, commit, paths) do
    args = if paths == :all, do: ["-rlz", commit], else: ["-lz", commit, "--" | paths]
    entries = git!(dir, ["ls-tree" | args]) |> String.split(<<0>>, trim: true)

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

      directory = AgentTalk.OS.realpath(path) || raise "Cannot resolve snapshot directory"
      before = AgentTalk.Results.files(directory, job.command["change_paths"])
      run.(Map.merge(job, %{directory: directory, before: before}))
    after
      File.rm_rf(path)
    end
  end

  defp git!(dir, args) do
    env = for key <- Map.keys(System.get_env()), String.starts_with?(key, "GIT_"), do: {key, nil}

    {bytes, 0} =
      System.cmd("git", ["--no-replace-objects", "--literal-pathspecs" | args],
        cd: dir,
        env: env
      )

    bytes
  end
end
