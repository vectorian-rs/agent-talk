defmodule AgentTalk.Browser do
  @moduledoc "Shared loopback form boundary. Each handler owns its cookie and permitted actions."
  import Plug.Conn
  alias AgentTalk.Store

  @limit 200_000

  def call(conn, cookie, page, submit) do
    conn = conn |> put_resp_header("referrer-policy", "same-origin") |> fetch_cookies()
    session = Map.get(conn.req_cookies, cookie, "")
    origin = get_req_header(conn, "origin")
    path = conn.request_path

    cond do
      conn.method == "GET" and origin == [] ->
        page.(conn, session, path)

      conn.method == "POST" and origin == ["http://127.0.0.1:#{get_sock_data(conn).port}"] and
        conn.query_string == "" and
          get_req_header(conn, "content-type") == ["application/x-www-form-urlencoded"] ->
        with {:ok, body, conn} when byte_size(body) <= @limit <- read_body(conn, length: @limit),
             fields = Enum.take(URI.query_decoder(body), 4),
             form = Map.new(fields),
             true <- length(fields) == map_size(form) and map_size(form) <= 3 do
          submit.(conn, path, session, form)
        else
          _ -> send_resp(conn, 400, "Invalid form")
        end

      true ->
        send_resp(conn, 403, "Forbidden")
    end
  end

  def csrf(key, path),
    do: :crypto.mac(:hmac, :sha256, key, path) |> Base.url_encode64(padding: false)

  def redirect(conn, path), do: conn |> put_resp_header("location", path) |> send_resp(303, "")

  def authorized_project(config, session, :project_read, id) do
    with {:ok, ids} <- Store.project_access(session, :project_read),
         true <- id in ids,
         {:ok, project} <- Map.fetch(config.projects, id) do
      {:ok, project}
    else
      :unauthorized -> :unauthorized
      _ -> :not_found
    end
  end

  def authorized_project(_, _, _, _), do: :unauthorized
end
