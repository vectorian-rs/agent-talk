defmodule AgentTalk.Projects do
  @moduledoc "Read-only projection of registered projects and their active plans."
  import Plug.Conn
  alias AgentTalk.{Browser, Checkout, Prompts, Store, View}

  @cookie "agent_talk_projects"
  @options [path: "/projects", http_only: true, same_site: "Strict"]

  def call(%{query_string: ""} = conn, config) do
    Browser.call(conn, @cookie, &page(&1, &2, &3, config), &submit/4)
  end

  def call(conn, _), do: send_resp(conn, 400, "Unexpected parameters")

  defp page(conn, session, "/projects", _config) do
    case Store.project_access(session, :project_list) do
      {:ok, rows} ->
        render(conn, View.projects(rows, Browser.csrf(session, "/projects")))

      :unauthorized ->
        render(conn, View.project_login(Store.project_login?(), nil))
    end
  end

  defp page(conn, session, "/projects/" <> id, config) do
    with {:ok, project} <- Browser.authorized_project(config, session, :project_read, id),
         overview = overview(config, id, project),
         {:ok, ^project} <- Browser.authorized_project(config, session, :project_read, id) do
      render(conn, View.project(id, overview), if(overview == :stale, do: 409, else: 200))
    else
      :unauthorized ->
        render(conn, View.project_login(Store.project_login?(), "Project access required."), 401)

      :not_found ->
        render(conn, View.project_error(), 404)
    end
  end

  defp submit(conn, "/projects", _, %{"code" => code} = fields) when map_size(fields) == 1 do
    case Store.project_access(String.trim(code), :login) do
      {:ok, session} ->
        conn |> put_resp_cookie(@cookie, session, @options) |> Browser.redirect("/projects")

      :unauthorized ->
        render(conn, View.project_login(Store.project_login?(), "Invalid or expired code."), 403)
    end
  end

  defp submit(conn, "/projects", session, %{"csrf" => token, "logout" => "1"} = fields)
       when map_size(fields) == 2 do
    if token == Browser.csrf(session, "/projects") and
         Store.project_access(session, :logout) == :ok do
      conn |> delete_resp_cookie(@cookie, @options) |> Browser.redirect("/projects")
    else
      send_resp(conn, 403, "Forbidden")
    end
  end

  defp submit(conn, _, _, _), do: send_resp(conn, 403, "Forbidden")

  defp render(conn, body, status \\ 200),
    do: conn |> put_resp_content_type("text/html") |> send_resp(status, body)

  defp overview(config, id, project) do
    case Store.plan(id) do
      nil ->
        :empty

      status ->
        with {:ok, ^project} <- Checkout.registered(config, id, Prompts.hash(project.directory)),
             {:ok, definition, spec, targets} <- Checkout.approved(id, project, config.catalog),
             true <- Checkout.matches?(definition, status),
             ^status <- Store.plan(id) do
          tasks = status["tasks"]
          attempts = Map.new(tasks, &{&1["id"], &1["attempts"]})
          rows = Enum.map(tasks, &row(&1, targets, attempts, project.bindings))

          %{
            commit: definition["commit"],
            revision: status["revision"],
            spec: spec,
            name: definition["spec"],
            tasks: rows,
            verified: Enum.count(rows, & &1.verified)
          }
        else
          _ -> :stale
        end
    end
  end

  defp row(task, targets, attempts, bindings) do
    id = task["id"]

    deps =
      for dep <- task["depends_on"] do
        {dep, dependency(attempts[dep], get_in(bindings, [id, dep]))}
      end

    %{
      id: id,
      target: targets[id],
      deps: deps,
      verified: Enum.any?(attempts[id], &verified?/1),
      attempts: Enum.map(attempts[id], &Map.take(&1, ~w(state exit outcome)))
    }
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
