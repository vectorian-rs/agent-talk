defmodule AgentTalk.Planning.Browser do
  @moduledoc "Loopback boundary for draft forms. Production has no grant issuer."
  import Plug.Conn
  alias Plug.Conn.Query
  alias AgentTalk.{Browser, Planning, View}

  @limit 512 * 1024
  @cookie "agent_talk_project"

  # Only an isolated server fixture supplies this lookup. Never read grants from the client.
  def session(conn, %{draft_expiry: lookup, projects: projects}, id) do
    with %{} <- projects[id],
         key when is_binary(key) and key != "" <- fetch_cookies(conn).req_cookies[@cookie],
         expires when is_integer(expires) <- lookup.(key, {id, :draft_author}),
         true <- (expires - System.monotonic_time(:second)) in 1..900 do
      key
    else
      _ -> nil
    end
  end

  def session(_, _, _), do: nil

  def call(conn, config, id) do
    conn = put_resp_header(conn, "referrer-policy", "same-origin")
    origin = get_req_header(conn, "origin")
    port = get_sock_data(conn).port

    cond do
      conn.remote_ip != {127, 0, 0, 1} or conn.port != port or conn.query_string != "" or
          conn.request_path != "/projects/#{id}/plan" ->
        send_resp(conn, 403, "Forbidden")

      conn.method == "GET" and origin == [] ->
        dispatch(conn, config, id, nil)

      conn.method == "POST" and origin == ["http://127.0.0.1:#{port}"] and
          get_req_header(conn, "content-type") == ["application/x-www-form-urlencoded"] ->
        submit(conn, config, id)

      true ->
        send_resp(conn, 403, "Forbidden")
    end
  end

  defp submit(conn, config, id) do
    case read_body(conn, length: @limit) do
      {:ok, body, conn} when byte_size(body) <= @limit -> dispatch(conn, config, id, body)
      {:error, _} -> send_resp(conn, 400, "Invalid form")
      {_, _, conn} -> send_resp(conn, 413, "Reduce the form to 512 KiB.")
    end
  end

  defp dispatch(conn, config, id, body) do
    with key when is_binary(key) <- session(conn, config, id),
         token = Browser.csrf(key, conn.request_path),
         {:ok, params} <- decode(body),
         true <- is_nil(body) or Plug.Crypto.secure_compare(token, params["csrf"] || "") do
      Planning.call(%{conn | body_params: params}, %{
        access: :draft_author,
        project_id: id,
        project: config.projects[id],
        catalog: config.catalog,
        csrf: token
      })
    else
      nil -> conn |> put_resp_content_type("text/html") |> send_resp(404, View.project_error())
      false -> send_resp(conn, 403, "Forbidden")
      :error -> send_resp(conn, 400, "Malformed planning form.")
    end
  end

  # One canonical shape per leaf. Reject aliases before Plug can collapse duplicates.
  @key ~r/\A(?:csrf|source|action|spec\[[a-z_]+\]|(?:tasks|scenarios)\[[1-9][0-9]?\]\[[a-z_]+\])\z/
  defp decode(nil), do: {:ok, %{}}

  defp decode(body) do
    with false <- Regex.match?(~r/%(?![a-fA-F0-9]{2})/, body),
         fields when length(fields) <= 512 <- String.split(body, "&", parts: 513),
         true <- Enum.all?(fields, &String.contains?(&1, "=")),
         pairs = Enum.to_list(URI.query_decoder(body)),
         true <- map_size(Map.new(pairs)) == length(fields),
         true <-
           Enum.all?(pairs, fn {key, value} ->
             Regex.match?(@key, key) and String.valid?(value) and
               not String.contains?(value, <<0>>)
           end) do
      {:ok,
       pairs |> Enum.reduce(Query.decode_init(), &Query.decode_each/2) |> Query.decode_done()}
    else
      _ -> :error
    end
  end
end
