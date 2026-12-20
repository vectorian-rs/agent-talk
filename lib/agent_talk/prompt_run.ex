defmodule AgentTalk.PromptRun do
  @moduledoc "Run one catalog activity through the same admission path as CLI run."
  import Plug.Conn
  alias AgentTalk.{Browser, Plan, Prompts, View}

  def call(conn, config, id, start) do
    with true <- conn.request_path == "/projects/#{id}/prompt" and conn.query_string == "",
         %{profiles: profiles} <- config.projects[id] do
      agents =
        for {name, command} <- Enum.sort(profiles), not Map.has_key?(command, "task") do
          %{
            name: name,
            model: get_in(command, ["pi", "model"]),
            output: "output" in (command["retain"] || [])
          }
        end

      context = %{
        id: id,
        catalog: config.catalog,
        agents: Enum.sort_by(agents, &is_nil(&1.model))
      }

      Browser.call(
        conn,
        config,
        fn conn, csrf, _ ->
          form = %{
            "csrf" => csrf,
            "request_id" => Base.encode16(:crypto.strong_rand_bytes(16), case: :lower)
          }

          page(conn, context, form)
        end,
        fn conn, _, csrf, form ->
          if form["csrf"] == csrf do
            submit(conn, context, form, start)
          else
            send_resp(conn, 403, "Refresh the form and try again.")
          end
        end,
        6
      )
    else
      _ -> send_resp(conn, 404, "Project not found")
    end
  end

  defp submit(conn, context, form, start) do
    with %{
           "action" => action,
           "profile" => profile,
           "activity" => selection,
           "input" => input,
           "request_id" => key
         } <- form,
         true <- action in ["preview", "run"] and Plan.label?(key),
         true <- Enum.any?(context.agents, &(&1.name == profile)),
         [activity, pin] <- String.split(selection, ":", parts: 2),
         true <- Prompts.activity?(activity),
         {:ok, %{digest: ^pin} = pack} <- Prompts.compose(context.catalog, [activity]),
         true <- String.valid?(input) do
      cond do
        byte_size(input) > 65_536 or String.trim(input) == "" ->
          page(conn, context, form,
            status: 400,
            message: "Enter a nonblank input up to 65,536 bytes."
          )

        action == "preview" ->
          page(conn, context, form, preview: pack)

        true ->
          request = %{
            "labels" => [context.id, profile, Path.basename(activity)],
            "parts" => [activity],
            "pin" => pin,
            "input" => input,
            "request_id" => key
          }

          case start.(request) do
            {:accepted, attempt} ->
              Browser.redirect(conn, "/review/#{attempt}")

            :conflict ->
              page(conn, context, form,
                status: 409,
                message: "Busy or conflicting request. Check Review before starting another run."
              )

            _ ->
              send_resp(conn, 400, "Check the registered profile and prompt selection.")
          end
      end
    else
      _ ->
        send_resp(
          conn,
          400,
          "Invalid or stale selection. Refresh and select a registered agent and activity."
        )
    end
  end

  defp page(conn, %{id: id, catalog: catalog, agents: agents}, form, opts \\ []) do
    activities = catalog.files |> Map.keys() |> Enum.filter(&Prompts.activity?/1) |> Enum.sort()

    groups =
      for category <- ~w(plan build deploy) do
        choices =
          for key <- activities,
              String.starts_with?(key, category <> "/") do
            {:ok, pack} = Prompts.compose(catalog, [key])

            title =
              case Path.basename(key) do
                "create-spec" -> "Create specification"
                slug -> slug |> String.replace("-", " ") |> String.capitalize()
              end

            {key <> ":" <> pack.digest, title}
          end

        {String.capitalize(category), choices}
      end

    body = View.prompt(id, groups, agents, form, opts[:preview], opts[:message])
    conn |> put_resp_content_type("text/html") |> send_resp(opts[:status] || 200, body)
  end
end
