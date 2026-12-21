defmodule AgentTalk.Browser do
  @moduledoc "Loopback forms for the local operator."
  import Plug.Conn

  @limit 200_000

  def call(conn, config, page, submit, max_fields \\ 3) do
    conn = put_resp_header(conn, "referrer-policy", "same-origin")
    token = csrf(config, conn.request_path)
    origin = get_req_header(conn, "origin")
    path = conn.request_path

    cond do
      conn.method == "GET" and origin == [] ->
        page.(conn, token, path)

      conn.method == "POST" and origin == ["http://127.0.0.1:#{get_sock_data(conn).port}"] and
        conn.query_string == "" and
          get_req_header(conn, "content-type") == ["application/x-www-form-urlencoded"] ->
        with {:ok, body, conn} when byte_size(body) <= @limit <- read_body(conn, length: @limit),
             fields = Enum.take(URI.query_decoder(body), max_fields + 1),
             form = Map.new(fields),
             true <- length(fields) == map_size(form) and map_size(form) <= max_fields do
          submit.(conn, path, token, form)
        else
          _ -> send_resp(conn, 400, "Invalid form")
        end

      true ->
        send_resp(conn, 403, "Forbidden")
    end
  end

  def csrf(%{csrf_key: key}, path),
    do: :crypto.mac(:hmac, :sha256, key, path) |> Base.url_encode64(padding: false)

  def redirect(conn, path), do: conn |> put_resp_header("location", path) |> send_resp(303, "")
end
