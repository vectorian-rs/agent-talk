defmodule AgentTalk.View do
  require EEx

  @states ~w(accepted running finished launch_failed cancelled timed_out interrupted)

  def filters(query) when byte_size(query) <= 256 do
    params = URI.decode_query(query)
    project = Map.get(params, "project", "")
    state = Map.get(params, "state", "")

    with true <- project == "" or AgentTalk.Plan.label?(project),
         true <- state == "" or state in @states,
         {page, ""} when page in 1..99_999_999 <- Integer.parse(Map.get(params, "page", "1")) do
      {project, state, page}
    else
      _ -> :error
    end
  end

  def filters(_), do: :error

  def overview({groups, rows}) do
    active =
      Enum.find(rows, fn [_, _, _, _, _, state | _] -> state in ["accepted", "running"] end)

    totals = for index <- [4, 5, 8, 9], do: Enum.sum_by(groups, &Enum.at(&1, index))
    stats = Enum.zip(~w(Attempts Finished Assessed Verified), totals)
    layout("Overview", summary(active, stats, rows, groups))
  end

  def history({project, state, page}, {rows, more}) do
    layout("Attempts", runs(project, state, page, rows, more, @states))
  end

  defp page_url(project, state, page) do
    params = URI.encode_query(project: project, state: state, page: page)
    h("/runs?" <> params)
  end

  defp h(nil), do: "—"
  defp h(value), do: Plug.HTML.html_escape(to_string(value))
  defp label(nil), do: "—"
  defp label(value), do: value |> String.replace("_", " ") |> String.capitalize() |> h()
  defp duration(nil), do: "—"
  defp duration(ms) when ms < 1000, do: "#{round(ms)} ms"
  defp duration(ms) when ms < 60_000, do: "#{Float.round(ms / 1000, 1)} s"
  defp duration(ms), do: "#{div(round(ms), 60_000)}m #{rem(div(round(ms), 1000), 60)}s"

  for {name, args} <- [
        layout: [:title, :body],
        summary: [:active, :stats, :rows, :groups],
        runs: [:project, :state, :page, :rows, :more, :states],
        attempts: [:rows]
      ] do
    EEx.function_from_file(:defp, name, Path.join(__DIR__, "view/#{name}.html.eex"), args,
      trim: true
    )
  end
end
