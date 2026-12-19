defmodule AgentTalk.Web do
  @behaviour Plug
  import Plug.Conn
  alias AgentTalk.{Execution, Checkout, Config, Plan, Prompts, Store}

  @fonts ~w(/assets/fonts/ibm-plex-mono.woff2 /assets/fonts/ibm-plex-sans.woff2 /assets/fonts/source-serif-4.woff2)

  @impl true
  def init(config), do: config

  @impl true
  def call(conn, config) do
    conn =
      conn
      |> put_resp_header("cache-control", "no-store")
      |> put_resp_header(
        "content-security-policy",
        "default-src 'none'; style-src 'self'; font-src 'self'; form-action 'self'; frame-ancestors 'none'; base-uri 'none'"
      )

    cond do
      conn.host != "127.0.0.1" ->
        send_resp(conn, 403, "Forbidden")

      conn.request_path == "/review" or String.starts_with?(conn.request_path, "/review/") ->
        AgentTalk.Review.call(conn)

      match?(["projects", _, "plan"], conn.path_info) ->
        [_, id, _] = conn.path_info
        AgentTalk.Planning.Browser.call(conn, config, id)

      not allowed_origin?(conn) ->
        send_resp(conn, 403, "Forbidden")

      conn.request_path == "/projects" or String.starts_with?(conn.request_path, "/projects/") ->
        AgentTalk.Projects.call(conn, config)

      conn.method == "GET" and conn.request_path in ["/assets/dashboard.css" | @fonts] ->
        "/assets/" <> file = conn.request_path
        type = if conn.request_path in @fonts, do: "font/woff2", else: "text/css"

        conn
        |> put_resp_content_type(type, nil)
        |> send_file(200, Application.app_dir(:agent_talk, "priv/static/" <> file))

      conn.method == "GET" and conn.request_path == "/" ->
        html(conn, AgentTalk.View.overview(Store.snapshot()))

      conn.method == "GET" and conn.request_path == "/runs" ->
        case AgentTalk.View.filters(conn.query_string) do
          {project, state, page} = filters ->
            html(conn, AgentTalk.View.history(filters, Store.runs(project, state, page)))

          :error ->
            send_resp(conn, 400, "Invalid filters")
        end

      not authorized?(conn, config) ->
        send_resp(conn, 401, "Unauthorized")

      conn.method == "GET" ->
        get(conn, conn.request_path)

      conn.method == "POST" and get_req_header(conn, "content-type") == ["application/json"] ->
        limit = if conn.request_path in ["/start", "/evidence"], do: 400_000, else: 4096

        with true <- within_limit?(get_req_header(conn, "content-length"), limit),
             {:ok, body, conn} when byte_size(body) <= limit <- read_body(conn, length: limit),
             {:ok, request} <- Config.decode_json(body) do
          case dispatch(conn.request_path, request, config) do
            {:ok, data} ->
              json(conn, 200, data)

            {:accepted, id} ->
              json(conn, 202, %{id: id})

            :references_required ->
              send_resp(conn, 422, "Output and evidence required for handoff")

            :conflict ->
              send_resp(conn, 409, "Busy or conflicting request")

            _ ->
              send_resp(conn, 400, "Invalid request or attempt state")
          end
        else
          _ -> send_resp(conn, 400, "Invalid request")
        end

      true ->
        send_resp(conn, 404, "Not found")
    end
  end

  # Browsers send Origin even for same-origin font requests. Never accept it on the API.
  defp allowed_origin?(conn) do
    case get_req_header(conn, "origin") do
      [] ->
        true

      [origin] when conn.method == "GET" and conn.request_path in @fonts ->
        origin == "http://127.0.0.1:#{conn.port}"

      _ ->
        false
    end
  end

  defp html(conn, body), do: conn |> put_resp_content_type("text/html") |> send_resp(200, body)

  defp get(conn, "/attempts/" <> id) when byte_size(id) == 32 do
    case Store.details(id) do
      nil -> send_resp(conn, 404, "Not found")
      details -> json(conn, 200, details)
    end
  end

  defp get(conn, _), do: send_resp(conn, 404, "Not found")

  defp within_limit?([], _), do: true

  defp within_limit?([length], limit),
    do: match?({n, ""} when n in 0..limit//1, Integer.parse(length))

  defp within_limit?(_, _), do: false

  defp json(conn, status, data),
    do: conn |> put_resp_content_type("application/json") |> send_resp(status, JSON.encode!(data))

  defp authorized?(conn, %{token_hash: hash}) do
    case get_req_header(conn, "authorization") do
      ["Bearer " <> token] -> :crypto.hash_equals(:crypto.hash(:sha256, token), hash)
      _ -> false
    end
  end

  defp dispatch("/review-code", req, _) when is_map(req) and map_size(req) == 0,
    do: {:ok, %{code: Store.review_code()}}

  defp dispatch("/tasks/" <> action, %{"project_id" => id, "root_digest" => digest} = req, config)
       when map_size(req) == 2 and action in ~w(status activate) do
    with {:ok, project} <- Checkout.registered(config, id, digest) do
      case action do
        "status" ->
          {:ok, %{plan: Store.plan(id)}}

        "activate" ->
          with {:ok, review} <- Checkout.review(id, project, config.catalog),
               do: Store.activate(id, review)
      end
    end
  end

  defp dispatch(
         "/tasks/preview",
         %{"project_id" => id, "root_digest" => root, "task_id" => task} = req,
         config
       )
       when map_size(req) == 3 do
    with {:ok, project} <- Checkout.registered(config, id, root),
         {:ok, job} <- Execution.resolve(config, id, project, Store.plan(id), task),
         true <- Store.available?(job.execution.bindings),
         do: {:ok, job.preview}
  end

  defp dispatch(
         "/tasks/run",
         %{
           "project_id" => id,
           "root_digest" => root,
           "task_id" => task,
           "request_id" => key,
           "prompt_pin" => prompt,
           "task_pin" => pin
         } = req,
         config
       )
       when map_size(req) == 6 do
    with true <- Plan.label?(key), {:ok, project} <- Checkout.registered(config, id, root) do
      Store.submit(key, Config.pin(config, id, {:task, req}), fn status ->
        with {:ok, %{preview: %{task_pin: ^pin, prompt_pin: ^prompt}} = job} <-
               Execution.resolve(config, id, project, status.(id), task),
             %{"pin" => ^pin, "id" => approval} <- project.approvals[task] do
          {:ok, put_in(job, [:execution, :approval], approval)}
        else
          _ -> :error
        end
      end)
    end
  end

  defp dispatch("/cancel", %{"id" => id} = req, _) when map_size(req) == 1 and is_binary(id) do
    if Store.cancel(id), do: {:ok, %{requested: true}}, else: :error
  end

  defp dispatch("/compose", parts, %{catalog: catalog}) when is_list(parts),
    do: Prompts.compose(catalog, parts)

  defp dispatch(
         "/start",
         %{"labels" => [project, profile, _] = labels, "request_id" => key} = req,
         config
       ) do
    with true <- Enum.all?([key | labels], &Plan.label?/1),
         %{profiles: profiles, directory: dir} <- config.projects[project],
         %{} = command <- profiles[profile],
         false <- Map.has_key?(command, "task"),
         true <- is_nil(command["pi"]) or map_size(req) == 5 do
      Store.submit(key, Config.pin(config, project, {:start, req}), fn _ ->
        with {:ok, pack, input} <- package(config.catalog, req) do
          {:ok,
           %{
             labels: labels,
             task: req["input"],
             manifest: Prompts.manifest(pack),
             directory: dir,
             command: command,
             execution: %{
               profile: profile,
               pi: command["pi"],
               stdin: Config.pin(config, project, input)
             },
             input: input
           }}
        end
      end)
    end
  end

  defp dispatch("/evidence", %{"id" => id, "content" => bytes} = req, _)
       when map_size(req) == 2 and is_binary(id) and is_binary(bytes) and
              byte_size(bytes) <= 65_536 do
    if String.trim(bytes) != "", do: Store.evidence(id, bytes), else: :error
  end

  defp dispatch("/assess", %{"id" => id, "outcome" => outcome} = req, _)
       when is_binary(id) and outcome in ~w(verified failed) do
    result =
      case req do
        %{"output" => output, "evidence" => ref} when map_size(req) == 4 ->
          Store.assess(id, outcome, [output, ref])

        _ when map_size(req) == 2 ->
          Store.assess(id, outcome)

        _ ->
          :error
      end

    if result == true, do: {:ok, %{}}, else: result
  end

  defp dispatch(_, _, _), do: :error
  defp package(_, req) when map_size(req) == 2, do: {:ok, %{stage: "track", digest: "-"}, ""}

  defp package(catalog, %{"parts" => parts, "pin" => pin, "input" => input} = req)
       when map_size(req) == 5 and is_list(parts) and is_binary(input) and
              byte_size(input) <= 65_536 do
    with true <- String.trim(input) != "" and Enum.all?(parts, &is_binary/1),
         {:ok, %{digest: ^pin} = pack} <- Prompts.compose(catalog, parts) do
      text = if String.ends_with?(input, "\n"), do: input, else: input <> "\n"
      {:ok, pack, pack.prompt <> "\n# Task\n\n" <> text}
    else
      _ -> :error
    end
  end

  defp package(_, _), do: :error
end
