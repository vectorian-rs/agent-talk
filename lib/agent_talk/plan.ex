defmodule AgentTalk.Plan do
  alias AgentTalk.Project

  @doc "Resolves one feature by spec name and stable plan ID without running its tasks."
  def preview!(root \\ File.cwd!(), spec, id) do
    project = Project.load!(root)

    unless project.settings["execution"]["approved_commands"] == ["mise"],
      do: raise(ArgumentError, "only mise is approved")

    data = feature!(root, spec, id)
    keys!(data, ~w(plan workflows))
    keys!(data["plan"], ~w(id goal requirements acceptance depends_on blocked_by))
    plan = Map.merge(%{"depends_on" => [], "blocked_by" => []}, data["plan"])

    definitions =
      for {phase, workflows} <- project.phases,
          {name, settings, steps, recovery} <- workflows,
          into: %{},
          do: {name, {phase, settings, steps, recovery}}

    instances = data["workflows"]

    unless is_map(instances) and map_size(instances) > 0,
      do: raise(ArgumentError, "missing workflows")

    tasks =
      Enum.reduce(instances, %{}, fn {instance, options}, tasks ->
        expand!(root, spec, definitions, instance, options, tasks)
      end)

    validate!(tasks)
    %{spec: spec, plan: plan, settings: project.settings, tasks: tasks}
  rescue
    error in [ArgumentError, File.Error] ->
      raise ArgumentError, "#{spec}/#{id}: #{Exception.message(error)}"
  end

  defp feature!(root, spec, id) do
    path = "agent-talk/execution-plans/#{spec}"

    unless Path.split(spec) == [spec] and safe!(root, path) == path,
      do: raise(ArgumentError, "invalid spec name")

    dir = Path.join(root, path)

    plans =
      for file <- File.ls!(dir), Path.extname(file) == ".toml", reduce: %{} do
        plans ->
          data = toml!(dir, file)
          name = data["plan"]["id"]

          if not is_binary(name) or name == "" or Map.has_key?(plans, name),
            do: raise(ArgumentError, "invalid or duplicate plan ID #{inspect(name)}")

          Map.put(plans, name, data)
      end

    edges = Map.new(plans, fn {name, data} -> {name, Map.get(data["plan"], "depends_on", [])} end)
    ancestors!(id, edges, %{}, [])
    plans[id]
  end

  defp expand!(root, spec, definitions, instance, options, tasks) do
    keys!(options, ~w(uses goal files write_paths depends_on on_failure directory args))
    uses = Map.get(options, "uses", instance)

    {phase, settings, steps, recovery} =
      definitions[uses] || raise(ArgumentError, "unknown workflow #{uses}")

    names = Enum.map(steps ++ recovery, &elem(&1, 0))
    routes = Map.get(options, "on_failure", %{})
    scopes = Map.get(options, "write_paths", %{})
    keys!(routes, names)
    keys!(scopes, names)
    directory = safe!(root, Map.get(options, "directory", "."))
    files = files!(root, spec, (settings["files"] || []) ++ (options["files"] || []))
    deps = Map.get(options, "depends_on", [])

    {tasks, _} =
      Enum.reduce(steps ++ recovery, {tasks, deps}, fn {name, executor, target, details} = step,
                                                       {tasks, deps} ->
        id = "#{instance}.#{name}"
        if Map.has_key?(tasks, id), do: raise(ArgumentError, "duplicate task #{id}")
        recover = step in recovery
        route = Map.get(routes, name, target && "#{instance}.#{target}")
        paths = Map.get(scopes, name, details["write_paths"] || [])

        task =
          Map.merge(details, %{
            "phase" => phase,
            "workflow" => instance,
            "uses" => uses,
            "goal" => options["goal"],
            "executor" => executor,
            "recovery" => recover,
            "on_failure" => route,
            "depends_on" => if(recover, do: [], else: deps),
            "write_paths" => Enum.map(paths, &scope!(root, spec, &1))
          })

        task =
          case executor do
            "agent" ->
              prompts = (details["additional_prompts"] || []) ++ [details["prompt"]]

              task
              |> Map.drop(~w(prompt additional_prompts))
              |> Map.put("files", files ++ files!(root, spec, details["files"] || []))
              |> Map.put("prompts", Enum.map(prompts, &prompt!(root, &1)))

            "command" ->
              Map.put(
                task,
                "command",
                command!(root, directory, details["command"], Map.get(options, "args", []))
              )

            _ ->
              raise ArgumentError, "#{id}: unknown executor"
          end

        {Map.put(tasks, id, task), [id]}
      end)

    tasks
  end

  defp files!(root, spec, files) do
    Enum.map(files, fn file ->
      path = safe!(root, String.replace(file["path"], "{name}", spec))

      unless File.regular?(Path.join(root, path)),
        do: raise(ArgumentError, "missing input #{path}")

      Map.put(file, "path", path)
    end)
  end

  defp command!(root, dir, ["mise", "run", name], args) when is_binary(name) and is_list(args) do
    unless Regex.match?(~r/\A[\w][\w.-]*(?::[\w.-]+)*\z/, name) and
             Enum.all?(
               args,
               &(is_binary(&1) and &1 not in ["::", ":::"] and not String.contains?(&1, <<0>>))
             ),
           do: raise(ArgumentError, "invalid mise task or arguments")

    path = Path.join(dir, "mise.toml")

    unless toml!(root, path)["tasks"][name],
      do: raise(ArgumentError, "#{path}: missing task #{name}")

    prefix = if dir == "", do: ["mise"], else: ["mise", "-C", dir]
    prefix ++ ["run", name] ++ if(args == [], do: [], else: ["--" | args])
  end

  defp command!(_, _, _, _), do: raise(ArgumentError, "expected one approved mise run command")

  defp prompt!(_root, text) when is_binary(text), do: %{"text" => text, "sha256" => hash(text)}

  defp prompt!(root, %{"file" => file}) do
    path = safe!(root, file)
    digest = Path.join(root, path) |> File.read!() |> hash()

    unless String.ends_with?(file, "-#{binary_part(digest, 0, 12)}.md"),
      do: raise(ArgumentError, "#{file}: bad SHA-256 pin")

    %{"file" => file, "sha256" => digest}
  end

  defp prompt!(_, _), do: raise(ArgumentError, "invalid prompt")
  defp hash(bytes), do: :crypto.hash(:sha256, bytes) |> Base.encode16(case: :lower)

  defp scope!(root, spec, path) do
    relative = safe!(root, String.replace(path, "{name}", spec))
    if relative == "", do: raise(ArgumentError, "invalid write scope #{path}")
    if String.ends_with?(path, "/"), do: relative <> "/", else: relative
  end

  defp safe!(root, path) do
    if not is_binary(path) or path == "" or String.contains?(path, <<0>>),
      do: raise(ArgumentError, "invalid path #{inspect(path)}")

    case Path.safe_relative(path, root) do
      {:ok, relative} -> relative
      :error -> raise ArgumentError, "#{path}: outside project"
    end
  end

  defp toml!(root, path) do
    case Path.join(root, safe!(root, path)) |> File.read!() |> TomlElixir.decode() do
      {:ok, data} -> data
      {:error, error} -> raise ArgumentError, "#{path}: #{Exception.message(error)}"
    end
  end

  defp keys!(map, allowed) do
    for key <- Map.keys(map) -- allowed, do: raise(ArgumentError, "unknown key #{key}")
  end

  defp validate!(tasks) do
    edges =
      Map.new(tasks, fn {id, task} ->
        route = task["on_failure"]

        if not is_nil(route) and not Map.has_key?(tasks, route),
          do: raise(ArgumentError, "#{id}: unknown failure target #{route}")

        {id, task["depends_on"]}
      end)

    ancestors = Enum.reduce(Map.keys(tasks), %{}, &ancestors!(&1, edges, &2, []))

    writes =
      for {id, task} <- tasks,
          path <- task["write_paths"],
          do: {id, String.trim_trailing(path, "/")}

    for {a, x} <- writes,
        {b, y} <- writes,
        a < b,
        a not in ancestors[b],
        b not in ancestors[a],
        x == y or String.starts_with?(x, y <> "/") or String.starts_with?(y, x <> "/") do
      raise ArgumentError, "conflicting writes: #{a} (#{x}) and #{b} (#{y})"
    end
  end

  defp ancestors!(id, edges, known, stack) do
    cond do
      Map.has_key?(known, id) ->
        known

      id in stack ->
        raise ArgumentError, "dependency cycle at #{id}"

      not Map.has_key?(edges, id) ->
        raise ArgumentError, "unknown prerequisite #{id}"

      true ->
        deps = edges[id]

        unless is_list(deps) and Enum.all?(deps, &is_binary/1),
          do: raise(ArgumentError, "#{id}: invalid prerequisites")

        known = Enum.reduce(deps, known, &ancestors!(&1, edges, &2, [id | stack]))
        Map.put(known, id, Enum.reduce(deps, MapSet.new(deps), &MapSet.union(known[&1], &2)))
    end
  end
end
