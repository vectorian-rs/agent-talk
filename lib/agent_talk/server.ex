defmodule AgentTalk.Server do
  @behaviour Plug
  import Plug.Conn
  alias AgentTalk.{API, History, Status}

  def init(opts) do
    History.recover(File.cwd!())
    opts
  end

  def call(%{method: "GET"} = conn, _) do
    if local?(conn), do: get(conn, conn.request_path), else: send_resp(conn, 404, "Not found")
  end

  def call(%{method: "POST", request_path: path} = conn, _)
      when path in ["/run", "/ui/run", "/api/run"] do
    with true <- local?(conn) and get_req_header(conn, "origin") == ["http://" <> authority(conn)],
         "" <- conn.query_string,
         [type] <- get_req_header(conn, "content-type"),
         {:ok, body, conn} <- read_body(conn, length: 4096) do
      case submit(path, type, body) do
        :busy ->
          error(conn, 409, "A task is already running in this worktree.")

        :invalid ->
          error(conn, 400, "Invalid approval")

        {:accepted, uuid, _} ->
          conn |> put_resp_header("location", "/api/run/" <> uuid) |> json(202, %{uuid: uuid})

        location ->
          location = if path == "/ui/run", do: "/ui" <> location, else: location
          conn |> put_resp_header("location", location) |> send_resp(303, "")
      end
    else
      false -> error(conn, 403, "Forbidden")
      _ -> error(conn, 400, "Invalid approval")
    end
  rescue
    error in [ArgumentError, File.Error] -> error(conn, 422, Exception.message(error))
  end

  def call(conn, _), do: send_resp(conn, 404, "Not found")

  defp get(conn, "/api/" <> path) do
    result =
      case {String.split(path, "/"), URI.query_decoder(conn.query_string) |> Enum.to_list()} do
        {["version"], []} ->
          %{version: to_string(Application.spec(:agent_talk, :vsn))}

        {["project"], []} ->
          API.project!() |> API.project_view()

        {["plans"], []} ->
          API.catalog!() |> API.catalog_view()

        {["plans", spec, plan], query} ->
          run =
            case query do
              [] -> nil
              [{"plan_run_id", run}] when is_binary(run) -> run
              _ -> raise ArgumentError, "Expected one plan_run_id"
            end

          API.plan!(URI.decode(spec), URI.decode(plan), run) |> API.plan_view()

        {["run", uuid], []} ->
          API.poll(uuid)

        {["attempts", id], []} ->
          if attempt = API.attempt(id), do: API.attempt_view(attempt)

        _ ->
          nil
      end

    if result, do: json(conn, 200, result), else: json(conn, 404, %{error: "Not found"})
  rescue
    error in [ArgumentError, File.Error] -> json(conn, 422, %{error: Exception.message(error)})
  end

  defp get(conn, path) when path in ["/", "/ui/"] do
    conn |> put_resp_header("location", "/ui") |> send_resp(302, "")
  end

  defp get(conn, "/ui"), do: project(conn, :overview)

  defp get(conn, "/ui/phases") do
    case fetch_query_params(conn).query_params do
      %{"phase" => phase, "workflow" => workflow} when is_binary(phase) and is_binary(workflow) ->
        project(conn, {phase, workflow})

      %{"phase" => phase} = params when map_size(params) == 1 and is_binary(phase) ->
        project(conn, {phase, nil})

      _ ->
        send_resp(conn, 404, "Not found")
    end
  end

  defp get(conn, "/status"), do: project(conn, :all)

  defp get(conn, path) when path in ["/plans", "/ui/plans"] do
    root = File.cwd!()

    case fetch_query_params(conn).query_params do
      params when map_size(params) == 0 ->
        plans(conn, root, 200, {:catalog, API.catalog!(), History.plan_activity(root)})

      %{"spec" => spec, "plan" => id} = params when is_binary(spec) and is_binary(id) ->
        plans(conn, root, 200, {:preview, API.plan!(spec, id, params["run"])})

      _ ->
        plans(conn, root, 400, {:error, "Choose a spec and a plan."})
    end
  rescue
    error in [ArgumentError, File.Error] ->
      plans(conn, File.cwd!(), 422, {:error, Exception.message(error)})
  end

  defp get(conn, path) when path in ["/attempts", "/ui/attempts"] do
    root = File.cwd!()
    evidence(conn, Status.history(root, History.list(root)))
  end

  defp get(conn, "/ui/attempts/" <> id), do: get(conn, "/attempts/" <> id)

  defp get(conn, "/attempts/" <> id) do
    root = File.cwd!()

    case API.attempt(id) do
      nil ->
        send_resp(conn, 404, "Not found")

      attempt ->
        conn =
          if attempt.status == "running", do: put_resp_header(conn, "refresh", "2"), else: conn

        evidence(conn, Status.attempt(root, attempt))
    end
  end

  defp get(conn, _), do: send_resp(conn, 404, "Not found")

  defp project(conn, selection) do
    case Status.html(API.project!(), selection) do
      nil -> send_resp(conn, 404, "Not found")
      html -> evidence(conn, html)
    end
  rescue
    error in ArgumentError ->
      conn |> put_resp_content_type("text/plain") |> send_resp(500, Exception.message(error))
  end

  defp submit(path, "application/x-www-form-urlencoded", body) when path in ["/run", "/ui/run"],
    do: submit(Enum.sort(URI.query_decoder(body)))

  defp submit("/api/run", type, body) do
    # Keep duplicate keys so ambiguous approvals fail the exact field match.
    with {:ok, "application", "json", _} <- Plug.Conn.Utils.media_type(type),
         {{:object, fields}, _, ""} <-
           JSON.decode(body, nil, object_finish: fn fields, acc -> {{:object, fields}, acc} end) do
      fields |> Enum.map(&approval_field/1) |> Enum.sort() |> API.run!()
    else
      _ -> :invalid
    end
  end

  defp submit(_, _, _), do: :invalid

  defp approval_field({"plan_run_id", run}) when is_integer(run) and run > 0,
    do: {"run", Integer.to_string(run)}

  defp approval_field({key, value} = field) when key != "run" and is_binary(value), do: field
  defp approval_field(_), do: :invalid

  defp submit([
         {"commit", sha},
         {"plan", plan},
         {"prerequisite", id},
         {"reviewed_hash", hash},
         {"spec", spec}
       ]) do
    case AgentTalk.Prerequisites.confirm!(File.cwd!(), spec, plan, id, hash, sha) do
      :ok -> "/plans?" <> URI.encode_query(spec: spec, plan: plan)
      :busy -> :busy
    end
  end

  defp submit(params) do
    case API.run!(params) do
      {:accepted, _, id} -> "/attempts/#{id}"
      other -> other
    end
  end

  defp error(%{request_path: "/api/run"} = conn, status, message),
    do: json(conn, status, %{error: message})

  defp error(conn, status, message),
    do: conn |> put_resp_content_type("text/plain") |> send_resp(status, message)

  defp json(conn, status, data) do
    conn
    |> put_resp_header("cache-control", "no-store")
    |> put_resp_content_type("application/json")
    |> send_resp(status, JSON.encode!(data, &encode/2))
  end

  defp encode(bytes, encoder) when is_binary(bytes) do
    value = if String.valid?(bytes), do: bytes, else: %{base64: Base.encode64(bytes)}
    JSON.protocol_encode(value, encoder)
  end

  defp encode(value, encoder), do: JSON.protocol_encode(value, encoder)

  defp evidence(conn, html) do
    conn
    |> put_resp_header("cache-control", "no-store")
    |> put_resp_header("x-frame-options", "DENY")
    |> put_resp_content_type("text/html")
    |> send_resp(200, html)
  end

  defp authority(conn), do: if(conn.port == 80, do: conn.host, else: "#{conn.host}:#{conn.port}")

  defp local?(conn) do
    conn.scheme == :http and conn.remote_ip == {127, 0, 0, 1} and
      conn.host in ["127.0.0.1", "localhost"] and
      get_req_header(conn, "host") in [[], [authority(conn)]]
  end

  defp plans(conn, root, status, view) do
    conn
    |> put_resp_header("x-frame-options", "DENY")
    |> put_resp_header("cache-control", "no-store")
    |> put_resp_content_type("text/html")
    |> send_resp(status, Status.plans(root, view))
  end
end
