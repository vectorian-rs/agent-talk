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

  def review(_, %{plan: nil}, _), do: :error

  def review(id, %{directory: dir, plan: plan} = project, catalog) do
    commit = plan["commit"]
    "commit\n" = git!(dir, ["cat-file", "-t", commit])
    ^id = identity!(file!(dir, commit, "agent-talk.toml"))
    spec = file!(dir, commit, ".agent-talk/specs/#{plan["spec"]}.md")
    true = String.valid?(spec) and String.trim(spec) != ""
    tasks = tasks!(dir, plan)
    TaskDefinition.preview!(catalog, project.guidance, tasks, hd(plan["tasks"]))
    graph = Enum.map(tasks, &Map.take(&1, ~w(id depends_on)))

    settings =
      Prompts.hash(
        :erlang.term_to_binary({project.guidance, catalog.config_digest}, [:deterministic])
      )

    {:ok, %{"commit" => commit, "spec" => plan["spec"], "tasks" => graph, "settings" => settings}}
  rescue
    _ -> :error
  end

  defp tasks!(dir, plan) do
    for id <- plan["tasks"] do
      %{"id" => ^id} =
        Prompts.decode_unique!(file!(dir, plan["commit"], ".agent-talk/tasks/#{id}.json"))
    end
  end

  def file!(dir, commit, path) do
    entry = git!(dir, ["ls-tree", "-lz", commit, "--", path])
    [meta, ^path] = :binary.split(String.trim_trailing(entry, <<0>>), "\t")
    [mode, "blob", oid, size] = String.split(meta)
    true = mode in ["100644", "100755"]
    true = String.to_integer(size) <= 65_536
    git!(dir, ["cat-file", "blob", oid])
  end

  defp root!(dir),
    do: git!(dir, ["rev-parse", "--show-toplevel"]) |> String.replace_suffix("\n", "")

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
