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

  def attempt(root, attempt), do: page(%{root: root}, {:attempt, attempt})
  def html(project), do: page(project, nil)
  def plans(root, view), do: page(%{root: root}, view)

  defp plan_link(spec, id), do: html_escape("/plans?" <> URI.encode_query(spec: spec, plan: id))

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

  defp label("files"), do: "Input files"
  defp label(key), do: key |> String.replace("_", " ") |> String.capitalize()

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
