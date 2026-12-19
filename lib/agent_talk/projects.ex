defmodule AgentTalk.Projects do
  @moduledoc "Read-only projection of registered projects and their active plans."
  import Plug.Conn
  alias AgentTalk.{Browser, Checkout, Prompts, Store, View}

  def call(%{method: "GET", query_string: "", remote_ip: {127, 0, 0, 1}} = conn, config) do
    conn = put_resp_header(conn, "referrer-policy", "no-referrer")
    page(conn, conn.request_path, config)
  end

  def call(conn, _), do: send_resp(conn, 403, "Forbidden")

  defp page(conn, "/projects", config) do
    ids =
      for id <- Map.keys(config.projects),
          match?({:ok, _}, Browser.authorized_project(config, :project_read, id)),
          do: id

    render(conn, View.projects(Store.project_list(Enum.sort(ids))))
  end

  defp page(conn, "/projects/" <> id, config) do
    case Browser.authorized_project(config, :project_read, id) do
      {:ok, project} ->
        overview = overview(config, id, project)
        author = AgentTalk.Planning.Browser.session(conn, config, id) != nil

        render(
          conn,
          View.project(id, overview, author),
          if(overview == :stale, do: 409, else: 200)
        )

      :not_found ->
        render(conn, View.project_error(), 404)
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
