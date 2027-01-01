defmodule AgentTalk.Plan do
  alias AgentTalk.Project

  defp approved!(project) do
    unless project.settings["execution"]["approved_commands"] == ["mise"],
      do: raise(ArgumentError, "only mise is approved")

    project
  end

  defp definitions(project) do
    for {phase, workflows} <- project.phases,
        {name, settings, steps, recovery} <- workflows,
        into: %{},
        do: {name, {phase, settings, steps, recovery}}
  end

  def ready?([{name, "command", _, _} | _], name), do: true
  def ready?(_, _), do: false

  def command!(root, workflow, name) when is_binary(root),
    do: command!(Project.load!(root), workflow, name)

  def command!(%{root: root} = project, workflow, name) do
    {phase, settings, steps, recovery} =
      definitions(approved!(project))[workflow] ||
        raise(ArgumentError, "Unknown workflow")

    unless ready?(steps, name), do: raise(ArgumentError, "Not a ready command task")
    keys!(settings, ~w(files directory))
    directory = safe!(root, Map.get(settings, "directory", "."))
    [{_, _, _, details} | _] = steps
    limits!(details)
    task = resolve!("command", details, root, %{directory: directory, args: []})

    definition = %{
      phase: phase,
      settings: settings,
      tasks: Enum.map(steps, &Tuple.to_list/1),
      recovery: Enum.map(recovery, &Tuple.to_list/1)
    }

    {definition, Map.drop(task, ~w(harness model effort))}
  end

  @doc "Resolves one feature by spec name and stable plan ID without running its tasks."
  def preview!(root \\ File.cwd!(), spec, id), do: preview!(root, spec, id, root)

  def preview!(root, spec, id, store) do
    project = Project.load!(root) |> approved!()
    limit!(project.settings["execution"], "max_concurrent_tasks")
    plans = feature!(root, spec, id)
    {data, revision} = plans[id]
    keys!(data, ~w(plan workflows))
    keys!(data["plan"], ~w(id goal requirements acceptance depends_on blocked_by))
    plan = Map.merge(%{"depends_on" => [], "blocked_by" => []}, data["plan"])

    unless is_binary(plan["goal"]) and String.trim(plan["goal"]) != "",
      do: raise(ArgumentError, "missing goal")

    for key <- ~w(requirements acceptance blocked_by), do: strings!(plan[key], key)

    definitions = definitions(project)

    instances = data["workflows"]

    unless is_map(instances) and map_size(instances) > 0,
      do: raise(ArgumentError, "missing workflows")

    tasks =
      Enum.reduce(instances, %{}, fn {instance, options}, tasks ->
        expand!(root, spec, definitions, instance, options, tasks)
      end)

    order = validate!(tasks)

    preview = %{
      root: Path.expand(root),
      spec: spec,
      plan: plan,
      revision: revision,
      prerequisites: AgentTalk.Prerequisites.status(store, root, spec, plan["depends_on"], plans),
      files: snapshots(root, project.settings, tasks),
      workflows: resolved_workflows(instances, tasks, order),
      settings: project.settings,
      tasks: tasks,
      order: order,
      definitions: %{workflows: definitions, tasks: project.task_catalog}
    }

    inputs =
      for id <- order,
          tasks[id]["executor"] == "agent",
          into: %{},
          do: {id, AgentTalk.Input.preview(preview, id)}

    Map.put(preview, :inputs, inputs)
  rescue
    error in [ArgumentError, File.Error] ->
      raise ArgumentError, "#{spec}/#{id}: #{Exception.message(error)}"
  end

  @directory "agent-talk/execution-plans"

  @doc "List plan metadata in filename order without resolving workflow inputs or commands."
  def catalog!(root) do
    dir = Path.join(root, safe!(root, @directory))

    if File.dir?(dir) do
      for spec <- Enum.sort(File.ls!(dir)),
          File.dir?(Path.join(root, safe!(root, Path.join(@directory, spec)))),
          plans = plans!(root, spec),
          plans != [] do
        {spec, Enum.map(plans, fn {data, _} -> data["plan"] end)}
      end
    else
      []
    end
  end

  def mise_files(root, task) do
    dirs =
      case task["command"] do
        ["mise", "-C", dir | _] -> Enum.scan(Path.split(dir), &Path.join(&2, &1))
        _ -> []
      end

    # mise also loads ancestor configurations for component commands.
    for dir <- ["" | dirs],
        path = Path.join(dir, "mise.toml"),
        File.exists?(Path.join(root, path)),
        do: path
  end

  defp snapshots(root, settings, tasks) do
    mise =
      for {_, %{"executor" => "command"} = task} <- tasks,
          path <- mise_files(root, task),
          uniq: true,
          do: path

    required = ["agent-talk.toml" | Map.values(settings["definitions"]) ++ mise]
    # Keep ranged selections in the attempt input, not a copy of the unselected lines.
    files =
      for {_, task} <- tasks, file <- task["files"] || [], map_size(file) == 1, do: file["path"]

    Map.new(Enum.uniq(required ++ files), &{&1, input_file!(root, &1)})
  end

  defp resolved_workflows(instances, tasks, order) do
    Map.new(instances, fn {name, options} ->
      ids = Enum.filter(order, &(tasks[&1]["workflow"] == name))
      {name, %{options: options, tasks: Map.take(tasks, ids), order: ids}}
    end)
  end

  defp feature!(root, spec, id) do
    plans = Map.new(plans!(root, spec), fn {data, _} = pair -> {data["plan"]["id"], pair} end)

    edges =
      Map.new(plans, fn {name, {data, _}} -> {name, Map.get(data["plan"], "depends_on", [])} end)

    ancestors!(id, edges, %{}, [])
    plans
  end

  def directory(spec), do: "#{@directory}/#{spec}"

  defp plans!(root, spec) do
    path = directory(spec)

    unless Path.split(spec) == [spec] and safe!(root, path) == path,
      do: raise(ArgumentError, "invalid spec name")

    dir = Path.join(root, path)

    {plans, _} =
      dir
      |> File.ls!()
      |> Enum.filter(&(Path.extname(&1) == ".toml"))
      |> Enum.sort()
      |> Enum.map_reduce(MapSet.new(), fn file, seen ->
        bytes = input_file!(dir, file)
        data = decode!(bytes, file)
        name = if is_map(data["plan"]), do: data["plan"]["id"]

        if not is_binary(name) or name == "" or name in seen,
          do:
            raise(ArgumentError, "#{spec}/#{file}: invalid or duplicate plan ID #{inspect(name)}")

        {{data, bytes}, MapSet.put(seen, name)}
      end)

    plans
  end

  defp expand!(root, spec, definitions, instance, options, tasks) do
    keys!(options, ~w(uses goal files write_paths depends_on on_failure directory args))
    uses = Map.get(options, "uses", instance)
    unless is_binary(uses), do: raise(ArgumentError, "invalid workflow for #{instance}")

    {phase, settings, steps, recovery} =
      definitions[uses] || raise(ArgumentError, "unknown workflow #{uses}")

    keys!(settings, ~w(files directory))
    if steps == [], do: raise(ArgumentError, "empty workflow #{uses}")
    names = Enum.map(steps ++ recovery, &elem(&1, 0))
    routes = Map.get(options, "on_failure", %{})
    scopes = Map.get(options, "write_paths", %{})
    keys!(routes, names)
    keys!(scopes, names)
    directory = safe!(root, Map.get(options, "directory", Map.get(settings, "directory", ".")))

    files =
      files!(root, spec, settings["files"] || []) ++
        files!(root, spec, Map.get(options, "files", []))

    inputs = %{spec: spec, files: files, directory: directory, args: Map.get(options, "args", [])}
    deps = Map.get(options, "depends_on", [])

    {tasks, _} =
      Enum.reduce(steps ++ recovery, {tasks, deps}, fn {name, executor, target, details} = step,
                                                       {tasks, deps} ->
        id = "#{instance}.#{name}"
        if Map.has_key?(tasks, id), do: raise(ArgumentError, "duplicate task #{id}")
        recover = step in recovery
        route = Map.get(routes, name, target && "#{instance}.#{target}")
        paths = Map.get(scopes, name, details["write_paths"] || [])

        limits!(details)
        strings!(paths, "write_paths")

        task =
          Map.merge(resolve!(executor, details, root, inputs), %{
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

        {Map.put(tasks, id, task), [id]}
      end)

    tasks
  end

  @common ~w(harness model effort timeout_seconds max_attempts write_paths)

  defp resolve!("agent", details, root, inputs) do
    keys!(details, @common ++ ~w(prompt additional_prompts files context output))
    context = Map.get(details, "context", [])
    strings!(context, "context")

    for source <- context,
        source not in ~w(workflows tasks evidence previous-output),
        do: raise(ArgumentError, "unknown context #{source}")

    prompts = Map.get(details, "additional_prompts", [])
    unless is_list(prompts), do: raise(ArgumentError, "invalid additional_prompts")

    details
    |> Map.drop(~w(prompt additional_prompts))
    |> Map.put("files", inputs.files ++ files!(root, inputs.spec, Map.get(details, "files", [])))
    |> Map.put("prompts", Enum.map(prompts ++ [details["prompt"]], &prompt!(root, &1)))
  end

  defp resolve!("command", details, root, inputs) do
    keys!(details, @common ++ ["command"])
    Map.put(details, "command", command!(root, inputs.directory, details["command"], inputs.args))
  end

  defp resolve!(executor, _, _, _),
    do: raise(ArgumentError, "unknown executor #{inspect(executor)}")

  defp files!(root, spec, files) do
    unless is_list(files), do: raise(ArgumentError, "invalid files")

    Enum.map(files, fn file ->
      keys!(file, ~w(path start end))
      first = Map.get(file, "start", 1)
      last = Map.get(file, "end", first)

      unless is_integer(first) and first > 0 and is_integer(last) and last >= first,
        do: raise(ArgumentError, "invalid file range")

      unless is_binary(file["path"]), do: raise(ArgumentError, "invalid file path")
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

    config = toml!(root, path)

    check_directory!(config["task_config"], path, "task_config")

    case config["tasks"] do
      %{^name => task} ->
        check_directory!(task, path, name)
        unless local_task?(task), do: raise(ArgumentError, "#{path}: invalid task #{name}")

      _ ->
        raise ArgumentError, "#{path}: missing task #{name}"
    end

    prefix = if dir == "", do: ["mise"], else: ["mise", "-C", dir]
    prefix ++ ["run", name] ++ if(args == [], do: [], else: ["--" | args])
  end

  defp command!(_, _, _, _), do: raise(ArgumentError, "expected one approved mise run command")

  defp check_directory!(%{"dir" => _}, path, name),
    do: raise(ArgumentError, "#{path}: #{name}.dir overrides the workflow directory")

  defp check_directory!(_, _, _), do: :ok

  defp local_task?(%{"run" => run}), do: commands?(run)
  defp local_task?(%{"depends" => [_ | _] = deps}), do: Enum.all?(deps, &is_binary/1)
  defp local_task?(shorthand), do: commands?(shorthand)

  defp commands?(run) do
    lines = List.wrap(run)
    lines != [] and Enum.all?(lines, &(is_binary(&1) and String.trim(&1) != ""))
  end

  defp prompt!(_root, text) when is_binary(text), do: %{"text" => text, "sha256" => hash(text)}

  defp prompt!(root, %{"file" => file} = prompt) when map_size(prompt) == 1 do
    digest = input_file!(root, file) |> hash()

    unless String.ends_with?(file, "-#{binary_part(digest, 0, 12)}.md"),
      do: raise(ArgumentError, "#{file}: bad SHA-256 pin")

    %{"file" => file, "sha256" => digest}
  end

  defp prompt!(_, _), do: raise(ArgumentError, "invalid prompt")
  defp hash(bytes), do: :crypto.hash(:sha256, bytes) |> Base.encode16(case: :lower)

  @doc "Check containment again at read time, including symlinks changed since resolution."
  def input_file!(root, path) do
    file = Path.join(root, safe!(root, path))
    unless File.regular?(file), do: raise(ArgumentError, "missing input #{path}")
    File.read!(file)
  end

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
    decode!(input_file!(root, path), path)
  end

  defp decode!(bytes, path) do
    case TomlElixir.decode(bytes) do
      {:ok, data} -> data
      {:error, error} -> raise ArgumentError, "#{path}: #{Exception.message(error)}"
    end
  end

  defp limits!(details) do
    for key <- ~w(timeout_seconds max_attempts), do: limit!(details, key)
  end

  defp limit!(settings, key) do
    unless is_integer(settings[key]) and settings[key] > 0,
      do: raise(ArgumentError, "invalid #{key}")
  end

  defp strings!(list, field) do
    unless is_list(list) and Enum.all?(list, &is_binary/1),
      do: raise(ArgumentError, "invalid #{field}")
  end

  defp keys!(map, allowed) do
    unless is_map(map), do: raise(ArgumentError, "expected a table, got #{inspect(map)}")
    for key <- Map.keys(map) -- allowed, do: raise(ArgumentError, "unknown key #{key}")
  end

  defp validate!(tasks) do
    edges =
      Map.new(tasks, fn {id, task} ->
        route = task["on_failure"]

        if not is_nil(route) and not Map.has_key?(tasks, route),
          do: raise(ArgumentError, "#{id}: unknown failure target #{inspect(route)}")

        strings!(task["depends_on"], "#{id} prerequisites")

        for dep <- task["depends_on"],
            tasks[dep]["recovery"],
            do: raise(ArgumentError, "#{id}: recovery-only prerequisite #{dep}")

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

    Enum.sort_by(Map.keys(tasks), fn id ->
      {tasks[id]["recovery"], MapSet.size(ancestors[id]), id}
    end)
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

        strings!(deps, "#{id} prerequisites")

        known = Enum.reduce(deps, known, &ancestors!(&1, edges, &2, [id | stack]))
        Map.put(known, id, Enum.reduce(deps, MapSet.new(deps), &MapSet.union(known[&1], &2)))
    end
  end
end
