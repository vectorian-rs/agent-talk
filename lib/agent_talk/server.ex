defmodule AgentTalk.Server do
  @behaviour Plug
  import Plug.Conn
  alias AgentTalk.{Command, History, Plan, Project, Status}

  def init(opts), do: opts

  def call(%{method: "GET", request_path: "/status"} = conn, _) do
    body = Project.load!() |> Status.html()

    conn
    |> put_resp_header("x-frame-options", "DENY")
    |> put_resp_content_type("text/html")
    |> send_resp(200, body)
  rescue
    error in ArgumentError ->
      conn |> put_resp_content_type("text/plain") |> send_resp(500, Exception.message(error))
  end

  def call(%{method: "GET", request_path: "/plans"} = conn, _) do
    root = File.cwd!()

    case fetch_query_params(conn).query_params do
      params when map_size(params) == 0 ->
        plans(conn, root, 200, {:catalog, Plan.catalog!(root)})

      %{"spec" => spec, "plan" => id} when is_binary(spec) and is_binary(id) ->
        plans(conn, root, 200, {:preview, Plan.preview!(root, spec, id)})

      _ ->
        plans(conn, root, 400, {:error, "Choose a spec and a plan."})
    end
  rescue
    error in [ArgumentError, File.Error] ->
      plans(conn, File.cwd!(), 422, {:error, Exception.message(error)})
  end

  def call(%{method: "POST", request_path: "/run"} = conn, _) do
    with true <- local?(conn) and get_req_header(conn, "origin") == ["http://" <> authority(conn)],
         "" <- conn.query_string,
         ["application/x-www-form-urlencoded"] <- get_req_header(conn, "content-type"),
         {:ok, body, conn} <- read_body(conn, length: 4096),
         location when is_binary(location) <- submit(Enum.sort(URI.query_decoder(body))) do
      conn |> put_resp_header("location", location) |> send_resp(303, "")
    else
      :busy -> send_resp(conn, 409, "A task is already running in this worktree.")
      false -> send_resp(conn, 403, "Forbidden")
      _ -> send_resp(conn, 400, "Expected a workflow and task")
    end
  rescue
    error in [ArgumentError, File.Error] ->
      conn |> put_resp_content_type("text/plain") |> send_resp(422, Exception.message(error))
  end

  def call(%{method: "GET", request_path: "/attempts"} = conn, _) do
    if local?(conn) do
      root = File.cwd!()
      evidence(conn, Status.history(root, History.list(root)))
    else
      send_resp(conn, 404, "Not found")
    end
  end

  def call(%{method: "GET", request_path: "/attempts/" <> id} = conn, _) do
    root = File.cwd!()

    with true <- local?(conn),
         attempt when not is_nil(attempt) <- History.get(root, id) do
      evidence(conn, Status.attempt(root, attempt))
    else
      _ -> send_resp(conn, 404, "Not found")
    end
  end

  def call(conn, _), do: send_resp(conn, 404, "Not found")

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
    case run(params) do
      id when is_integer(id) -> "/attempts/#{id}"
      other -> other
    end
  end

  defp run([{"task", task}, {"workflow", workflow}]),
    do: Command.run!(File.cwd!(), workflow, task)

  defp run([{"plan", plan}, {"preview", digest}, {"spec", spec}, {"task", id}]),
    do: AgentTalk.Attempt.run!(File.cwd!(), spec, plan, id, digest)

  defp run(_), do: :invalid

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
