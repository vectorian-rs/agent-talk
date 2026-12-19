defmodule AgentTalk.TaskControls do
  @moduledoc """
  Project task controls, deliberately not routed. The server session lookup must
  return nil for unknown or revoked keys, or a monotonic expiry (seconds) and
  explicit {project, action} grants. No grants come from request parameters.
  """
  import Plug.Conn
  alias AgentTalk.{Browser, Checkout, Execution, Plan, Prompts, Store, View}
  require EEx

  def call(
        %{host: "127.0.0.1", remote_ip: {127, 0, 0, 1}, query_string: ""} = conn,
        config,
        lookup
      ) do
    Browser.call(
      conn,
      "agent_talk_project",
      fn conn, key, path -> handle(conn, key, path, nil, config, lookup) end,
      fn conn, path, key, form -> handle(conn, key, path, form, config, lookup) end
    )
  end

  def call(conn, _, _), do: send_resp(conn, 403, "Forbidden")

  defp handle(conn, key, path, form, config, lookup) do
    with ["", "projects", id, kind, value] <- String.split(path, "/"),
         true <- key != "" and Plan.label?(id) and Plan.label?(value),
         %{expires: expires, grants: %MapSet{} = grants} when is_integer(expires) <- lookup.(key),
         true <- expires > System.monotonic_time(:second),
         true <- permitted?(kind, id, grants, form),
         %{directory: dir} <- config.projects[id],
         root = Prompts.hash(dir),
         {:ok, project} <- Checkout.registered(config, id, root) do
      csrf = Browser.csrf(key, path)

      case {kind, form} do
        {"tasks", nil} ->
          preview(conn, config, id, project, value, if({id, :submit} in grants, do: csrf))

        {"tasks", %{"csrf" => ^csrf, "request_id" => request, "pins" => pins}}
        when map_size(form) == 3 ->
          identity = %{"project_id" => id, "root_digest" => root, "task_id" => value}
          run(conn, config, project, identity, request, pins, {id, :attempt_read} in grants)

        {"attempts", nil} ->
          case Store.planned_attempt(id, value) do
            nil -> missing(conn)
            attempt -> html(conn, monitor(attempt, if({id, :cancel} in grants, do: csrf)))
          end

        {"attempts", %{"csrf" => ^csrf, "cancel" => "1"}} when map_size(form) == 2 ->
          cancel(conn, id, value)

        _ ->
          send_resp(conn, 403, "Invalid form. Refresh and try again.")
      end
    else
      _ -> missing(conn)
    end
  end

  defp permitted?("tasks", id, grants, form),
    do: {id, :task_preview} in grants and (is_nil(form) or {id, :submit} in grants)

  defp permitted?("attempts", id, grants, form),
    do: {id, :attempt_read} in grants and (is_nil(form) or {id, :cancel} in grants)

  defp permitted?(_, _, _, _), do: false

  defp preview(conn, config, id, project, task, csrf) do
    with %{"tasks" => tasks} = status <- Store.plan(id),
         %{} = row <- Enum.find(tasks, &(&1["id"] == task)) do
      result = Execution.preview(config, id, project, status, task)

      if status == Store.plan(id) do
        model = summary(result, project, row, status)

        form =
          if csrf && model.blockers == [],
            do: %{csrf: csrf, request: Base.encode16(:crypto.strong_rand_bytes(16), case: :lower)}

        html(conn, task_page(id, task, status["revision"], status["commit"], model, form))
      else
        send_resp(conn, 409, "Plan changed. Refresh the preview.")
      end
    else
      _ -> missing(conn)
    end
  end

  defp summary(:error, _, _, _) do
    %{
      details: nil,
      deps: nil,
      blockers: [
        "Cannot resolve this task. Ask the owner to check the pinned source and execution profile."
      ]
    }
  end

  defp summary({availability, p}, project, row, status) do
    approved = match?({:ok, _}, Execution.approval(project, row["id"], p.task_pin))

    deps =
      for dep <- row["depends_on"] do
        selected = get_in(project.bindings, [row["id"], dep])
        task = Enum.find(status["tasks"], &(&1["id"] == dep))
        attempt = Enum.find(task["attempts"], &(&1["id"] == selected))

        case attempt do
          nil -> {dep, nil, "No verified selection"}
          _ -> {dep, selected, String.capitalize(attempt["outcome"] || "unassessed")}
        end
      end

    blockers =
      for {true, reason} <- [
            {availability == :unbound,
             "Select a verified attempt with output and evidence for each dependency."},
            {not approved and availability != :unbound,
             "Owner approval required for this task pin."},
            {availability == :unavailable,
             "A selected result or its evidence is unavailable or expired."},
            {not Store.idle?(),
             "Execution capacity unavailable. Wait for work and cleanup to finish, then refresh."}
          ],
          do: reason

    details = %{
      target: p.task["target"],
      requested: p.task["tools"],
      profile: p.profile,
      permissions: Map.take(p.permissions, ~w(harness version model tools)),
      components: p.manifest["components"],
      task_pin: p.task_pin,
      prompt_pin: p.prompt_pin,
      approved: approved
    }

    %{
      details: details,
      deps: deps,
      blockers: blockers
    }
  end

  defp run(conn, config, project, identity, request, pins, read?) do
    with true <- Plan.label?(request),
         [task_pin, prompt_pin] <- String.split(pins, ":", parts: 2),
         true <- Enum.all?([task_pin, prompt_pin], &Regex.match?(~r/\A[a-f0-9]{64}\z/, &1)) do
      req =
        Map.merge(identity, %{
          "request_id" => request,
          "task_pin" => task_pin,
          "prompt_pin" => prompt_pin
        })

      case Execution.submit(config, project, req) do
        {:accepted, attempt} when read? ->
          Browser.redirect(conn, "/projects/#{identity["project_id"]}/attempts/#{attempt}")

        {:accepted, _} ->
          html(conn, "<h1>Request accepted</h1><p>Request ID: #{h(request)}</p>")

        :conflict ->
          send_resp(
            conn,
            409,
            "Check request history, execution capacity and evidence before submitting again."
          )

        _ ->
          send_resp(
            conn,
            409,
            "Refresh the preview and check the active plan, pins, bindings and owner approval."
          )
      end
    else
      _ -> send_resp(conn, 400, "Invalid request. Refresh the preview.")
    end
  end

  defp cancel(conn, project, id) do
    case Store.planned_attempt(project, id) do
      nil ->
        missing(conn)

      _ ->
        # Ownership is immutable. Store matches this exact ID against the active
        # worker, even if it finished or was replaced since the scoped read.
        Store.cancel(id)
        Browser.redirect(conn, conn.request_path)
    end
  end

  defp missing(conn), do: send_resp(conn, 404, "Not found")

  defp html(conn, body),
    do: conn |> put_resp_content_type("text/html") |> send_resp(200, View.project_page(body))

  defp h(nil), do: "—"
  defp h(value), do: Plug.HTML.html_escape(to_string(value))
  defp tools([]), do: "None"
  defp tools(names), do: h(Enum.join(names, ", "))
  defp time(ms), do: DateTime.from_unix!(ms, :millisecond) |> DateTime.to_iso8601()

  EEx.function_from_file(
    :defp,
    :task_page,
    Path.join(__DIR__, "view/task_page.html.eex"),
    [:project, :task, :revision, :commit, :model, :form],
    trim: true
  )

  EEx.function_from_file(
    :defp,
    :monitor,
    Path.join(__DIR__, "view/monitor.html.eex"),
    [:a, :csrf],
    trim: true
  )
end
