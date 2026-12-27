defmodule AgentTalk.Status do
  require EEx
  import Plug.HTML, only: [html_escape: 1]

  EEx.function_from_file(:defp, :page, Path.join(__DIR__, "status.html.eex"), [:project])

  def html(project), do: page(project)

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
