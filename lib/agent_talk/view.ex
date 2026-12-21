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

  def reviews(rows, page, more), do: layout("Review", review_list(rows, page, more))
  def result(details, csrf), do: layout("Review", review_result(details, csrf))

  @doc "Wrap compiled, already escaped feature HTML in the shared project layout."
  def project_page(body), do: layout("Projects", body)

  def prompt(id, groups, agents, form, preview, message),
    do: project_page(prompt_run(id, groups, agents, form, preview, message))

  def projects(rows), do: project_page(project_list(rows))
  def project(id, overview), do: project_page(project_detail(id, overview))

  def project_history(id, activity, page, rows, more),
    do: project_page(history_table(id, activity, page, rows, more))

  defp history_url(id, activity, page \\ 1) do
    params = if activity, do: [activity: activity], else: []
    params = if page == 1, do: params, else: params ++ [page: page]
    query = if params == [], do: "", else: "?" <> URI.encode_query(params)
    h("/projects/#{id}/history" <> query)
  end

  defp measured_duration(nil), do: "Unknown"
  defp measured_duration(ms), do: duration(ms)
  def profile_label(name, nil), do: name

  def profile_label(name, pi) do
    level = if pi["thinking"], do: " · Thinking: " <> pi["thinking"], else: ""
    "Pi · " <> pi["model"] <> level <> " · " <> name
  end

  defp known(nil), do: "Unknown"
  defp known(value), do: h(value)
  defp assessment(nil), do: "Unassessed"
  defp assessment(value), do: label(value)
  defp prompt_version("-"), do: "None"
  defp prompt_version(digest), do: known(digest)

  def project_error,
    do: project_page(~s(<h1>Project unavailable</h1><a href="/projects">Back to projects</a>))

  def review_error(message),
    do:
      layout(
        "Review",
        ~s(<h1>Review</h1><p>#{h(message)}</p><a href="/review">Back to review</a>)
      )

  defp page_url(project, state, page) do
    params = URI.encode_query(project: project, state: state, page: page)
    h("/runs?" <> params)
  end

  defp file_type(nil), do: "Deleted"
  defp file_type(%{"executable" => true}), do: "Executable"
  defp file_type(_), do: "File"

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
        prompt_run: [:id, :groups, :agents, :form, :preview, :message],
        project_list: [:rows],
        project_detail: [:id, :overview],
        history_table: [:id, :activity, :page, :rows, :more],
        execution_details: [:d],
        review_list: [:rows, :page, :more],
        review_result: [:d, :csrf],
        attempts: [:rows]
      ] do
    EEx.function_from_file(:defp, name, Path.join(__DIR__, "view/#{name}.html.eex"), args,
      trim: true
    )
  end
end
