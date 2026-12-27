defmodule AgentTalk.Status do
  require EEx
  import Plug.HTML, only: [html_escape: 1]

  EEx.function_from_file(:defp, :page, Path.join(__DIR__, "status.html.eex"), [:rows])

  def html(project), do: page(rows(project))

  def text(project) do
    Enum.map_join(rows(project), "\n", fn {depth, title, settings} ->
      indent = String.duplicate("  ", depth)
      Enum.join([indent <> title | Enum.map(settings, &(indent <> "  " <> &1))], "\n")
    end)
  end

  defp rows(project) do
    header = [
      {0, "#{Path.basename(project.root)} (#{project.root})", []},
      {0, project.counts, []}
    ]

    settings = for {key, values} <- project.settings, do: {0, key, fields(values)}

    tree =
      Enum.flat_map(project.phases, fn {phase, workflows} ->
        [{0, phase, []} | Enum.flat_map(workflows, &workflow_rows/1)]
      end)

    header ++ settings ++ tree
  end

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
