defmodule AgentTalk.Projects do
  @moduledoc "Read-only projection of registered projects and their active plans."
  import Plug.Conn
  alias AgentTalk.{Checkout, Prompts, Store, View}

  def call(%{method: "GET", remote_ip: {127, 0, 0, 1}} = conn, config) do
    conn = put_resp_header(conn, "referrer-policy", "no-referrer")

    case conn.path_info do
      ["projects", id, "history"] when is_map_key(config.projects, id) -> history(conn, id)
      _ when conn.query_string == "" -> page(conn, conn.request_path, config)
      _ -> send_resp(conn, 403, "Forbidden")
    end
  end

  def call(conn, _), do: send_resp(conn, 403, "Forbidden")

  defp history(conn, id) do
    with {"", "", page} <- View.filters(conn.query_string),
         activity = URI.decode_query(conn.query_string)["activity"],
         true <-
           is_nil(activity) or
             Regex.match?(~r/\A(plan|build|deploy|stages)\/[a-z][a-z0-9-]*\z/, activity) do
      {rows, rest} = Store.project_history(id, activity, page)
      render(conn, View.project_history(id, activity, page, rows, rest != []))
    else
      _ -> send_resp(conn, 400, "Invalid history filter")
    end
  end

  defp page(conn, "/projects", config) do
    ids = Map.keys(config.projects)

    render(conn, View.projects(Store.project_list(Enum.sort(ids))))
  end

  defp page(conn, "/projects/" <> id, config) do
    case config.projects[id] do
      nil ->
        render(conn, View.project_error(), 404)

      project ->
        overview = overview(config, id, project)

        render(
          conn,
          View.project(id, overview),
          if(overview == :stale, do: 409, else: 200)
        )
    end
  end

  defp render(conn, body, status \\ 200),
    do: conn |> put_resp_content_type("text/html") |> send_resp(status, body)

  defp overview(config, id, project) do
    case Store.plan(id) do
      nil ->
        :empty

      status ->
        with {:ok, ^project} <- Checkout.registered(config, id, Prompts.hash(project.directory)),
             {:ok, definition, spec, definitions} <-
               Checkout.approved(id, project, config.catalog),
             true <- Checkout.matches?(definition, status),
             ^status <- Store.plan(id) do
          tasks = status["tasks"]
          attempts = Map.new(tasks, &{&1["id"], &1["attempts"]})
          {sections, scenarios} = AgentTalk.Planning.Review.specification(spec)

          rows =
            Enum.zip_with(tasks, definitions, fn task, definition ->
              summary = AgentTalk.Planning.Review.task(definition, config.catalog, scenarios)
              row(task, summary, attempts, project.bindings)
            end)

          %{
            commit: definition["commit"],
            revision: status["revision"],
            sections: sections,
            scenarios: scenarios,
            name: definition["spec"],
            tasks: rows,
            verified: Enum.count(rows, & &1.verified)
          }
        else
          _ -> :stale
        end
    end
  end

  defp row(task, summary, attempts, bindings) do
    id = task["id"]

    deps =
      for dep <- task["depends_on"] do
        {dep, dependency(attempts[dep], get_in(bindings, [id, dep]))}
      end

    Map.merge(summary, %{
      deps: deps,
      verified: Enum.any?(attempts[id], &verified?/1),
      attempts: Enum.map(attempts[id], &Map.take(&1, ~w(state exit outcome)))
    })
  end

  defp verified?(attempt), do: attempt["state"] == "finished" and attempt["outcome"] == "verified"

  defp dependency(attempts, selected) do
    verified = Enum.filter(attempts, &verified?/1)
    attempt = Enum.find(verified, &(&1["id"] == selected))

    cond do
      verified == [] ->
        "Blocked: independent verification required"

      is_nil(selected) ->
        "Blocked: select a verified result in the server configuration"

      is_nil(attempt) ->
        "Blocked: selection is not verified on this revision"

      not Store.available?([
        %{attempt: selected, output: attempt["output"], evidence: attempt["evidence"]}
      ]) ->
        "Blocked: result or evidence unavailable"

      true ->
        "Verified references selected"
    end
  end
end
