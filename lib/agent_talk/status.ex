defmodule AgentTalk.Status do
  require EEx
  import Plug.HTML, only: [html_escape: 1]

  EEx.function_from_file(:defp, :page, Path.join(__DIR__, "status.html.eex"), [:project, :view])

  EEx.function_from_file(:defp, :plan_view, Path.join(__DIR__, "plans.html.eex"), [
    :view,
    :render_fields
  ])

  EEx.function_from_file(:defp, :attempt_view, Path.join(__DIR__, "attempt.html.eex"), [
    :attempt,
    :render_fields
  ])

  EEx.function_from_file(:defp, :workflow_view, Path.join(__DIR__, "workflow.html.eex"), [
    :project,
    :workflow,
    :render_fields
  ])

  EEx.function_from_file(:defp, :history_view, Path.join(__DIR__, "history.html.eex"), [:attempts])

  def history(root, attempts), do: page(%{root: root}, {:history, attempts})
  def attempt(root, attempt), do: page(%{root: root}, {:attempt, attempt})
  def html(project, selection \\ :all)
  def html(project, :all), do: page(project, {:settings, :all})

  def html(project, {phase, name}) do
    with {_, workflows} <- List.keyfind(project.phases, phase, 0),
         selected when selected != [] <-
           Enum.filter(workflows, &(is_nil(name) or elem(&1, 0) == name)) do
      page(project, {:settings, {phase, name, selected}})
    else
      _ -> nil
    end
  end

  def plans(root, view), do: page(%{root: root}, view)

  defp duration(nil), do: "—"
  defp duration(ms) when ms >= 60_000, do: "#{div(ms, 60_000)}m #{div(rem(ms, 60_000), 1000)}s"
  defp duration(ms) when ms >= 1000, do: "#{div(ms, 1000)}s"
  defp duration(ms), do: "#{ms} ms"

  defp printable(bytes), do: bytes |> String.replace_invalid() |> String.replace(<<0>>, "�")
  defp escaped(value), do: value |> to_string() |> printable() |> html_escape()

  defp result_groups(a) do
    execution = [
      status: a.status,
      exit_code: a.code,
      elapsed: a.ms,
      approval_wait_ms: a.approval_wait_ms
    ]

    usage = [
      input_tokens: a.input_tokens,
      output_tokens: a.output_tokens,
      tool_calls: a.tool_calls,
      cost: a.cost,
      currency: a.currency
    ]

    workflow = [
      workflow_run: a.run,
      attempt: a.count,
      workflow_start: a.start,
      attempt_start: a.time
    ]

    plan = if p = a.plan, do: [spec: p.spec, plan: p.id, plan_run: p.run, plan_start: p.start]
    environment = [worktree: a.worktree, project: a.plan && a.plan.project, command: a.command]

    [
      {"Execution", execution},
      {"Usage", usage},
      {"Workflow", workflow},
      {"Plan", plan},
      {"Environment", Enum.reject(environment, &is_nil(elem(&1, 1)))}
    ]
  end

  defp result_summary(a) do
    if a.assembled && a.output do
      a.output
      |> String.replace(~r/\A(OK|ERR)\r?\n/, "\\1 ")
      |> String.split("\n", parts: 2)
      |> hd()
    end
  end

  defp evidence(a) do
    prompts =
      for {{data, hash}, i} <-
            Enum.with_index(Enum.zip(a.prompts || [], a.prompt_hashes || []), 1),
          do: {"Prompt #{i}", data, hash}

    files =
      if p = a.plan do
        [
          {"Plan revision", p.revision, p.revision_hash}
          | for({name, bytes} <- Enum.sort(p.files), do: {name, bytes, p.file_hashes[name]})
        ]
      else
        []
      end

    [
      {"Output", a.output, a.output_hash},
      {"Files changed", a.changes, nil},
      {"Diff", a.diff, a.diff_hash},
      {"Tool trace", a.trace, a.trace_hash},
      {"Assembled input", a.assembled, a.assembled_hash},
      {"Input manifest", a.manifest, a.manifest_hash},
      {"Feedback", a.feedback, a.feedback_hash}
    ] ++
      prompts ++
      [
        {"Workflow definition", a.workflow_definition, a.workflow_hash},
        {"Task definition", a.task_definition, a.task_hash}
      ] ++ files
  end

  defp plan_groups(spec, plans, activity) do
    groups =
      Enum.group_by(plans, fn plan ->
        case activity[{spec, plan["id"]}] do
          %{status: "running"} ->
            "Running"

          %{verdict: "ERR"} ->
            "Last attempt failed"

          %{} ->
            "Recorded runs"

          nil ->
            cond do
              plan["blocked_by"] not in [nil, []] -> "Blocked"
              plan["depends_on"] not in [nil, []] -> "With prerequisites"
              true -> "No prerequisites"
            end
        end
      end)

    for title <- [
          "Running",
          "Last attempt failed",
          "Recorded runs",
          "No prerequisites",
          "With prerequisites",
          "Blocked"
        ],
        entries = groups[title],
        do: {title, entries}
  end

  defp phase_link(phase, workflow \\ nil) do
    params = if workflow, do: [phase: phase, workflow: workflow], else: [phase: phase]
    html_escape("/ui/phases?" <> URI.encode_query(params))
  end

  defp plan_link(spec, id),
    do: html_escape("/ui/plans?" <> URI.encode_query(spec: spec, plan: id))

  defp task_state(_, %{verdict: nil}, _), do: "Running"
  defp task_state(_, %{verdict: "ERR"}, _), do: "Failed"
  defp task_state(_, %{verdict: "OK"}, _), do: "Last attempt passed"
  defp task_state(_, _, %{"recovery" => true}), do: "Recovery only"
  defp task_state(%{status: "Running"}, _, _), do: "Waiting"
  defp task_state(%{next: nil}, _, _), do: "Not run"
  defp task_state(_, _, _), do: "Blocked"

  defp plan_fields(task) do
    fields = Map.drop(task, ~w(phase workflow executor recovery depends_on on_failure))
    fields = if task["uses"] == task["workflow"], do: Map.delete(fields, "uses"), else: fields

    fields =
      if task["executor"] == "command",
        do: Map.drop(fields, ~w(harness model effort)),
        else: fields

    Map.reject(fields, fn {_, value} -> is_nil(value) end)
  end

  def text(project) do
    header = [
      {0, "#{Path.basename(project.root)} (#{project.root})", []},
      {0, project.counts, []}
    ]

    settings = for {key, values} <- project.settings, do: {0, key, fields(values)}

    Enum.map_join(header ++ settings ++ tree(project), "\n", fn {depth, title, settings} ->
      indent = String.duplicate("  ", depth)
      Enum.join([indent <> title | Enum.map(settings, &(indent <> "  " <> &1))], "\n")
    end)
  end

  defp tree(project) do
    Enum.flat_map(project.phases, fn {phase, workflows} ->
      [{0, phase, []} | Enum.flat_map(workflows, &workflow_rows/1)]
    end)
  end

  defp label("timeout_seconds"), do: "Timeout [s]"
  defp label("approval_wait_ms"), do: "Approval wait [ms]"
  defp label("files"), do: "Input files"
  defp label(key), do: key |> String.replace("_", " ") |> String.capitalize()

  defp setting(key, n) when key in ~w(input_tokens output_tokens tool_calls) and is_integer(n),
    do: String.replace(Integer.to_string(n), ~r/(?<=[0-9])(?=([0-9]{3})+$)/, ",")

  defp setting(_, []), do: "None"
  defp setting("command", args) when is_list(args), do: Enum.join(args, " ")

  defp setting("additional_prompts", prompts) when is_list(prompts),
    do: Enum.map_join(prompts, "\n\n", &setting("prompt", &1))

  defp setting("prompts", %{"file" => path, "sha256" => hash}),
    do: "Type: file\nPath: #{path}\nSHA-256: #{hash}"

  defp setting("prompts", %{"text" => text, "sha256" => hash}),
    do: "Type: inline\nText: #{text}\nSHA-256: #{hash}"

  defp setting("prompt", %{"file" => path}), do: "Type: file\nPath: #{path}"
  defp setting("prompt", text) when is_binary(text), do: "Type: inline\nText: #{text}"
  defp setting(key, list) when is_list(list), do: Enum.map_join(list, "\n", &setting(key, &1))
  defp setting(_, %{"path" => path} = file) when map_size(file) == 1, do: path

  defp setting(_, map) when is_map(map) do
    Enum.map_join(map, " · ", fn {key, value} -> "#{label(key)}: #{setting(key, value)}" end)
  end

  defp setting(_, value), do: to_string(value)

  defp workflow_rows({name, settings, steps, recovery}) do
    normal = Enum.map(steps, &task_row(&1, 2))

    extra =
      if recovery == [],
        do: [],
        else: [{2, "Recovery only", []} | Enum.map(recovery, &task_row(&1, 3))]

    [{1, name, fields(settings)} | normal ++ extra]
  end

  defp task_row({name, executor, target, settings}, depth) do
    route = if target, do: "   ERR → #{target}", else: ""
    {depth, "#{name}   #{executor}#{route}", fields(settings)}
  end

  defp fields(settings) do
    for {key, value} <- Enum.sort(settings) do
      "#{key} = #{inspect(value, limit: :infinity, printable_limit: :infinity, charlists: :as_lists)}"
    end
  end
end
