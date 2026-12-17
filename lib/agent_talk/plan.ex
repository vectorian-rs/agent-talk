defmodule AgentTalk.Plan do
  @moduledoc "Validate a project plan and preview one isolated task. No execution or approval."
  alias AgentTalk.Prompts

  @fields ~w(id activity target input result check tools methods depends_on)

  def preview!(catalog, project, tasks, id) do
    validate_project!(catalog, project)
    {task, deps, selection} = select!(tasks, id, &selection!(catalog, project, &1, &2))
    {:ok, pack} = Prompts.compose(catalog, selection)
    Map.merge(pack, %{task: render(task), depends_on: deps})
  end

  @doc "Check all IDs and dependencies in order, using the supplied task format validator."
  def select!(tasks, id, validate) do
    unless is_list(tasks) and tasks != [], do: raise(ArgumentError, "expected a task list")

    indexed =
      tasks
      |> Enum.with_index(1)
      |> Enum.reduce(%{}, fn {task, index}, seen ->
        unless is_map(task) and label?(task["id"]) and not Map.has_key?(seen, task["id"]),
          do: raise(ArgumentError, "missing, invalid or repeated ID at task #{index}")

        deps = Map.get(task, "depends_on", [])

        unless is_list(deps) and Enum.uniq(deps) == deps and
                 Enum.all?(deps, &Map.has_key?(seen, &1)),
               do: raise(ArgumentError, "invalid dependencies at task #{index}")

        Map.put(seen, task["id"], {task, deps, validate.(task, index)})
      end)

    indexed[id] || raise ArgumentError, "unknown task ID"
  end

  def validate_project!(catalog, %{"targets" => targets, "tools" => tools} = project)
      when map_size(project) == 2 and is_map(targets) and map_size(targets) > 0 do
    unless parts?(catalog, "tooling", tools), do: raise(ArgumentError, "invalid project tools")

    Enum.each(targets, fn {name, stacks} ->
      unless label?(name) and parts?(catalog, "stacks", stacks),
        do: raise(ArgumentError, "invalid project target or stack")
    end)
  end

  def validate_project!(_, _), do: raise(ArgumentError, "expected project targets and tools")

  defp selection!(catalog, project, task, index) do
    activity = task["activity"]
    stacks = project["targets"][task["target"]]
    tools = Map.get(task, "tools", [])
    methods = Map.get(task, "methods", [])

    unless Map.keys(task) -- @fields == [] and is_list(stacks) and
             Prompts.activity?(activity) and Map.has_key?(catalog.files, activity) and
             Enum.all?(~w(input result check), &text?(task[&1])) and
             parts?(catalog, "verification", methods) and parts?(catalog, "tooling", tools) and
             tools -- project["tools"] == [],
           do: raise(ArgumentError, "invalid fields or guidance at task #{index}")

    verification = keys("verification", methods)

    unless Prompts.compatible_methods?(activity, verification),
      do: raise(ArgumentError, "incompatible verification methods at task #{index}")

    [activity] ++ keys("stacks", stacks) ++ verification ++ keys("tooling", tools)
  end

  defp keys(folder, names), do: Enum.map(names, &(folder <> "/" <> &1))

  defp parts?(catalog, folder, names) do
    is_list(names) and Enum.uniq(names) == names and Enum.all?(names, &is_binary/1) and
      Enum.all?(keys(folder, names), &Map.has_key?(catalog.files, &1))
  end

  @doc "Shared identifier syntax for projects, profiles, targets and tasks."
  def label?(s), do: is_binary(s) and Regex.match?(~r/\A[a-zA-Z0-9_-]{1,40}\z/, s)

  defp text?(s), do: is_binary(s) and String.trim(s) != ""

  defp render(task) do
    """
    #{task["id"]} (#{task["target"]})
    Input: #{task["input"]}
    Result: #{task["result"]}
    Check: #{task["check"]}
    """
  end
end
