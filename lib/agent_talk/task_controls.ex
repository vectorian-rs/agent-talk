defmodule AgentTalk.TaskControls do
  @moduledoc "Local controls for one planned attempt. Not mounted by Web."
  import Plug.Conn
  alias AgentTalk.{Browser, Checkout, Execution, Plan, Prompts, Store, View}
  require EEx

  def call(
        %{host: "127.0.0.1", remote_ip: {127, 0, 0, 1}, query_string: ""} = conn,
        config
      ) do
    Browser.call(
      conn,
      config,
      fn conn, token, path -> handle(conn, token, path, nil, config) end,
      fn conn, path, token, form -> handle(conn, token, path, form, config) end
    )
  end

  def call(conn, _), do: send_resp(conn, 403, "Forbidden")

  defp handle(conn, csrf, path, form, config) do
    with ["", "projects", id, kind, value] <- String.split(path, "/"),
         true <- kind in ["tasks", "attempts"] and Plan.label?(id) and Plan.label?(value),
         %{directory: dir} <- config.projects[id],
         root = Prompts.hash(dir),
         {:ok, project} <- Checkout.registered(config, id, root) do
      case {kind, form} do
        {"tasks", nil} ->
          preview(conn, config, id, project, value, csrf)

        {"tasks", %{"csrf" => ^csrf, "request_id" => request, "pins" => pins}}
        when map_size(form) == 3 ->
          identity = %{"project_id" => id, "root_digest" => root, "task_id" => value}
          run(conn, config, project, identity, request, pins)

        {"attempts", nil} ->
          case Store.planned_attempt(id, value) do
            nil -> missing(conn)
            attempt -> html(conn, monitor(attempt, csrf))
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

  defp preview(conn, config, id, project, task, csrf) do
    with %{"tasks" => tasks} = status <- Store.plan(id),
         %{} = row <- Enum.find(tasks, &(&1["id"] == task)) do
      result = Execution.preview(config, id, project, status, task)

      if status == Store.plan(id) do
        model = summary(result, project, row, status)

        form =
          if model.blockers == [],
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
        "Cannot resolve this task. Check the pinned source and execution profile."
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
             "Task approval required for this task pin."},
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

  defp run(conn, config, project, identity, request, pins) do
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
        {:accepted, attempt} ->
          Browser.redirect(conn, "/projects/#{identity["project_id"]}/attempts/#{attempt}")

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
            "Refresh the preview and check the active plan, pins, bindings and task approval."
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
