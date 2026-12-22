defmodule AgentTalk.Planning.Draft do
  @moduledoc "Translate draft fields into the existing task contract and review files."
  alias AgentTalk.{Checkout, Plan, TaskDefinition}

  @spec_fields [
    {"spec", "Specification ID"},
    {"request", "Feature request"},
    {"behavior", "Requirements and observable behavior"},
    {"findings", "Repository findings and relevant context"},
    {"constraints", "Constraints"},
    {"decisions", "Technical decisions"},
    {"verification", "Independent verification criteria"},
    {"questions", "Open questions, decisions or missing inputs (optional; clear once resolved)"}
  ]
  @scenario_fields [
    {"id", "Scenario ID"},
    {"must", "MUST (use NOT for refusals)"},
    {"when", "WHEN"},
    {"then", "THEN"}
  ]
  @task_fields [
    {"id", "Task ID"},
    {"depends_on", "Earlier task IDs (optional)"},
    {"covers", "Scenario IDs covered"},
    {"objective", "Objective"},
    {"inputs", "Required inputs and formats"},
    {"output", "Expected output"},
    {"context", "Context paths in pinned source (one per line)"},
    {"constraints", "Constraints and implementation decisions"},
    {"simplify", "Simplification pass"},
    {"retest", "Retest and expected result"},
    {"check", "Independent domain check and required evidence"},
    {"target", "Target"},
    {"harness", "Harness"},
    {"model", "Model"},
    {"tools", "Requested tools (optional)"},
    {"prompts", "Exact catalog paths relative to prompts/, activity first"}
  ]

  def fields(:spec), do: @spec_fields
  def fields(:scenarios), do: @scenario_fields
  def fields(:tasks), do: @task_fields

  def required?(key), do: key not in ~w(questions depends_on tools)

  def coverage(scenarios, tasks) do
    for s <- scenarios do
      ids = for t <- tasks, s["id"] in words(t["covers"] || ""), do: t["id"] || ""
      {s["id"], ids}
    end
  end

  def spec_errors(%{spec: spec, scenarios: scenarios}) do
    ids = Enum.map(scenarios, & &1["id"])

    required(spec, :spec, "Specification") ++
      problem(not Plan.label?(spec["spec"]), "Use a valid specification ID.") ++
      problem(
        spec["questions"] != "",
        "Resolve open questions and missing inputs before export."
      ) ++
      problem(scenarios == [], "Add an acceptance scenario.") ++
      problem(Enum.uniq(ids) != ids, "Give each scenario a unique ID.") ++
      row_errors(scenarios, :scenarios, "Scenario")
  end

  def validate(%{scenarios: scenarios, tasks: tasks} = draft, context) do
    ids = Enum.map(scenarios, & &1["id"])

    errors =
      spec_errors(draft) ++
        problem(tasks == [], "Add a task.") ++
        row_errors(tasks, :tasks, "Task") ++
        for(
          {task, i} <- Enum.with_index(tasks, 1),
          draft.feature["name"] not in [nil, ""],
          task["id"] != task_id(draft, i),
          do: "Task #{i}: use #{task_id(draft, i)} for this feature."
        ) ++
        for({id, []} <- coverage(scenarios, tasks), do: "Assign scenario #{id} to a task.") ++
        for {t, i} <- Enum.with_index(tasks, 1),
            covers = words(t["covers"]),
            covers == [] or covers -- ids != [],
            do: "Task #{i}: list existing scenario IDs once each."

    if errors == [] do
      definitions = Enum.map(tasks, &definition(&1, scenarios))
      validate_files(draft, definitions, context)
    else
      {:error, errors}
    end
  end

  defp row_errors(rows, group, title) do
    Enum.flat_map(Enum.with_index(rows, 1), fn {row, i} ->
      label = "#{title} #{i}"

      required(row, group, label) ++
        problem(not Plan.label?(row["id"]), "#{label}: use a valid ID.")
    end)
  end

  defp required(row, group, label) do
    for {key, name} <- fields(group),
        required?(key),
        row[key] == "",
        do: "#{label}: #{name} is required."
  end

  defp problem(true, message), do: [message]
  defp problem(false, _), do: []
  defp words(text), do: String.split(text)

  def scenario(s), do: "#{s["id"]}: MUST #{s["must"]} WHEN #{s["when"]} THEN #{s["then"]}"

  def task_id(draft, i),
    do: draft.spec["spec"] <> "-" <> String.pad_leading(to_string(i), 2, "0")

  def task_row(task, scenarios) do
    desc = task["task_description"]
    covers = Enum.map_join(desc["acceptance"], " ", &Map.fetch!(scenarios, &1))
    %{} = fields = constraint_fields(desc["constraints"])
    [_ | _] = paths = desc["context"]

    task
    |> Map.take(~w(id target harness model))
    |> Map.merge(fields)
    |> Map.merge(%{
      "covers" => covers,
      "objective" => desc["objective"],
      "check" => desc["check"],
      "context" => Enum.join(paths, "\n"),
      "tools" => Enum.join(task["tools"], " "),
      "prompts" => Enum.join(task["prompts"], " "),
      "depends_on" => Enum.join(task["depends_on"], " ")
    })
  end

  def constraint_fields([
        "Inputs: " <> inputs,
        "Output: " <> output,
        constraints,
        "Simplify: " <> simplify,
        "Retest: " <> retest
      ]) do
    %{
      "inputs" => inputs,
      "output" => output,
      "constraints" => constraints,
      "simplify" => simplify,
      "retest" => retest
    }
  end

  def constraint_fields(_), do: nil

  defp definition(t, scenarios) do
    covers = words(t["covers"])
    acceptance = for s <- scenarios, s["id"] in covers, do: scenario(s)

    t
    |> Map.take(~w(id target harness model))
    |> Map.merge(%{
      "version" => 1,
      "depends_on" => words(t["depends_on"]),
      "tools" => words(t["tools"]),
      "prompts" => words(t["prompts"]),
      "task_description" => %{
        "objective" => t["objective"],
        "acceptance" => acceptance,
        "context" => String.split(t["context"], "\n") |> Enum.map(&String.trim/1),
        "constraints" => [
          "Inputs: " <> t["inputs"],
          "Output: " <> t["output"],
          t["constraints"],
          "Simplify: " <> t["simplify"],
          "Retest: " <> t["retest"]
        ],
        "check" => t["check"]
      }
    })
  end

  defp validate_files(draft, tasks, context) do
    spec = {".agent-talk/specs/#{draft.spec["spec"]}.md", markdown(draft, context.project_id)}

    files = [
      spec | for(t <- tasks, do: {".agent-talk/tasks/#{t["id"]}.json", JSON.encode!(t) <> "\n"})
    ]

    names = Enum.map(files, fn {name, _} -> String.downcase(name) end)

    cond do
      Enum.uniq(names) != names ->
        {:error, ["Use unique task IDs even on case-insensitive filesystems."]}

      Enum.any?(files, fn {_, bytes} -> byte_size(bytes) > 65_536 end) ->
        {:error, ["Shorten the specification or tasks to 64 KiB per file."]}

      true ->
        TaskDefinition.validate_set!(context.catalog, context.project.guidance, tasks)

        case Checkout.planning_context(context.project, draft.source, tasks) do
          :ok ->
            {:ok, files}

          :error ->
            {:error,
             [
               "Check context paths: use regular files at the pinned revision, not task definitions, directories or symlinks."
             ]}
        end
    end
  rescue
    e in ArgumentError -> {:error, [validation_error(Exception.message(e))]}
  end

  defp validation_error("invalid dependencies" <> _ = message),
    do: message <> ". List each prerequisite once, after its task appears in the order."

  defp validation_error(message), do: message

  defp markdown(draft, id) do
    sections =
      for {key, name} <- @spec_fields,
          key not in ~w(spec questions),
          do: "## #{name}\n\n" <> literal(draft.spec[key])

    sections =
      if draft.feature["name"] in [nil, ""],
        do: sections,
        else: ["## Feature name\n\n" <> literal(draft.feature["name"]) | sections]

    cases =
      for {s, {_, ids}} <- Enum.zip(draft.scenarios, coverage(draft.scenarios, draft.tasks)),
          do: literal(scenario(s) <> "\nTasks: " <> Enum.join(ids, ", "))

    Enum.join(
      ["# #{draft.spec["spec"]}", "Project: `#{id}` · Source: `#{draft.source}`"] ++
        sections ++ ["## Acceptance scenarios"] ++ cases,
      "\n\n"
    ) <> "\n"
  end

  # Treat draft text as literal Markdown, not active links or raw HTML.
  defp literal(value), do: "    " <> String.replace(value, "\n", "\n    ")
end
