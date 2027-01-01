defmodule AgentTalk.Project do
  def load!(root \\ File.cwd!()) do
    config = read!(root, "agent-talk.toml", false)
    pins = config["definitions"]
    groups = read!(root, pins["workflows"])
    definitions = read!(root, pins["tasks"])
    phases = groups["phases"]
    workflows = override(groups, config, "workflows")
    defaults = config["defaults"] || %{}

    tasks =
      definitions
      |> override(config, "tasks")
      |> Map.new(fn {name, settings} -> {name, merge(defaults, settings)} end)

    grouped =
      Enum.group_by(Enum.sort(workflows), fn {name, workflow} ->
        phase = workflow["phase"]

        unless phase in phases,
          do: raise(ArgumentError, "#{name}: unknown phase #{inspect(phase)}")

        phase
      end)

    tree =
      for phase <- phases do
        children =
          for {name, workflow} <- Map.get(grouped, phase, []) do
            steps = workflow["tasks"]
            recovery = Map.get(workflow, "recovery", [])
            routes = Map.get(workflow, "on_failure", %{})
            members = steps ++ recovery

            for task <- members ++ Map.keys(routes) ++ Map.values(routes) do
              unless task in members and Map.has_key?(tasks, task),
                do: raise(ArgumentError, "#{name}: unknown task #{inspect(task)}")
            end

            resolve = fn task ->
              {executor, details} = Map.pop(tasks[task], "executor")
              {task, executor, routes[task], details}
            end

            settings = Map.drop(workflow, ~w(phase tasks recovery on_failure))
            {name, settings, Enum.map(steps, resolve), Enum.map(recovery, resolve)}
          end

        {phase, children}
      end

    %{
      root: root,
      settings: Map.take(config, ~w(definitions defaults execution)),
      counts:
        "#{length(phases)} phases, #{map_size(workflows)} workflows, #{map_size(tasks)} task definitions",
      task_catalog: tasks,
      phases: tree
    }
  end

  @doc "Check containment again at read time, including symlinks changed since resolution."
  def input_file!(root, path) do
    file = Path.join(root, safe!(root, path))
    unless File.regular?(file), do: raise(ArgumentError, "missing input #{path}")
    File.read!(file)
  end

  def safe!(root, path) do
    if not is_binary(path) or path == "" or String.contains?(path, <<0>>),
      do: raise(ArgumentError, "invalid path #{inspect(path)}")

    case Path.safe_relative(path, root) do
      {:ok, relative} -> relative
      :error -> raise ArgumentError, "#{path}: outside project"
    end
  end

  defp override(source, config, key) do
    Enum.reduce(config[key] || %{}, source[key], fn {name, changes}, definitions ->
      unless Map.has_key?(definitions, name),
        do: raise(ArgumentError, "unknown #{key} override: #{name}")

      Map.update!(definitions, name, &merge(&1, changes))
    end)
  end

  defp merge(base, changes) when is_map(base) and is_map(changes),
    do: Map.merge(base, changes, fn _, old, new -> merge(old, new) end)

  defp merge(_, changes), do: changes

  defp read!(root, path, pinned \\ true)

  defp read!(root, path, pinned) when is_binary(path) do
    with {:ok, relative} <- Path.safe_relative(path, root),
         {:ok, bytes} <- File.read(Path.join(root, relative)) do
      if pinned do
        hash = :crypto.hash(:sha256, bytes) |> Base.encode16(case: :lower) |> binary_part(0, 12)

        unless String.ends_with?(path, "-#{hash}.toml"),
          do: raise(ArgumentError, "#{path}: bad SHA-256 pin")
      end

      case TomlElixir.decode(bytes) do
        {:ok, data} ->
          data

        {:error, error} ->
          raise ArgumentError, "#{path}: invalid TOML: #{Exception.message(error)}"
      end
    else
      :error -> raise ArgumentError, "#{path}: outside project"
      {:error, reason} -> raise ArgumentError, "#{path}: #{:file.format_error(reason)}"
    end
  end

  defp read!(_, path, _),
    do: raise(ArgumentError, "agent-talk.toml: invalid definition path #{inspect(path)}")
end
