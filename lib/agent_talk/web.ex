defmodule AgentTalk.Web do
  @behaviour Plug
  import Plug.Conn
  alias AgentTalk.{Config, Prompts, Store}

  @impl true
  def init(config), do: config

  @impl true
  def call(conn, config) do
    conn =
      conn
      |> put_resp_header("cache-control", "no-store")
      |> put_resp_header(
        "content-security-policy",
        "default-src 'none'; style-src 'unsafe-inline'; frame-ancestors 'none'"
      )

    cond do
      conn.host != "127.0.0.1" or get_req_header(conn, "origin") != [] ->
        send_resp(conn, 403, "Forbidden")

      conn.method == "GET" and conn.request_path == "/" ->
        conn
        |> put_resp_content_type("text/html")
        |> send_resp(200, AgentTalk.View.render(Store.snapshot()))

      not authorized?(conn, config) ->
        send_resp(conn, 401, "Unauthorized")

      conn.method == "POST" and get_req_header(conn, "content-type") == ["application/json"] ->
        with {:ok, body, conn} when byte_size(body) <= 4096 <- read_body(conn, length: 4096),
             {:ok, request} <- Config.decode_json(body),
             {:ok, response} <- dispatch(conn.request_path, request, config) do
          conn
          |> put_resp_content_type("application/json")
          |> send_resp(200, JSON.encode!(response))
        else
          _ -> send_resp(conn, 400, "Invalid request or attempt state")
        end

      true ->
        send_resp(conn, 404, "Not found")
    end
  end

  defp authorized?(conn, %{token_hash: hash}) do
    case get_req_header(conn, "authorization") do
      ["Bearer " <> token] -> :crypto.hash_equals(:crypto.hash(:sha256, token), hash)
      _ -> false
    end
  end

  defp dispatch("/compose", parts, %{catalog: catalog}) when is_list(parts),
    do: Prompts.compose(catalog, parts)

  defp dispatch(
         "/start",
         %{"labels" => [project, profile, _] = labels, "parts" => parts, "pin" => pin} = req,
         config
       )
       when map_size(req) == 3 and is_list(parts) do
    with true <- Enum.all?(labels, &label?/1),
         %{profiles: profiles} <- config.projects[project],
         true <- Map.has_key?(profiles, profile),
         {:ok, pack} <- package(config.catalog, parts, pin) do
      manifest = Prompts.manifest(pack)
      id = Store.record(labels, pack.stage, pack.digest, manifest)
      {:ok, Map.put(pack, :id, id)}
    end
  end

  defp dispatch("/show", %{"id" => id} = req, _) when map_size(req) == 1 and is_binary(id) do
    case Store.details(id) do
      nil -> :error
      data -> {:ok, data}
    end
  end

  defp dispatch("/finish", %{"id" => id, "code" => code} = req, _)
       when is_binary(id) and is_integer(code) and code in 0..255 do
    valid = map_size(req) == 2 or (map_size(req) == 3 and AgentTalk.Pi.valid?(req["pi"]))
    if valid and Store.finish(id, code, req["pi"]), do: {:ok, %{}}, else: :error
  end

  defp dispatch("/assess", %{"id" => id, "outcome" => outcome} = req, _)
       when map_size(req) == 2 and is_binary(id) and outcome in ["verified", "failed"] do
    if Store.assess(id, outcome), do: {:ok, %{}}, else: :error
  end

  defp dispatch(_, _, _), do: :error
  defp package(_, [], ""), do: {:ok, %{stage: "track", prompt: "", digest: "-"}}

  defp package(catalog, parts, pin) do
    case Prompts.compose(catalog, parts) do
      {:ok, %{digest: ^pin} = pack} -> {:ok, pack}
      _ -> :error
    end
  end

  defp label?(s), do: is_binary(s) and Regex.match?(~r/\A[a-zA-Z0-9_-]{1,40}\z/, s)
end
