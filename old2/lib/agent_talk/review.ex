defmodule AgentTalk.Review do
  @moduledoc "Local review forms. Never accept API credentials or dispatch execution requests."
  import Plug.Conn
  alias AgentTalk.{Store, View}

  import AgentTalk.Browser, only: [redirect: 2]

  def call(conn, config), do: AgentTalk.Browser.call(conn, config, &page/3, &submit/4)

  defp page(conn, _, "/review") do
    case View.filters(conn.query_string) do
      {"", "", page} ->
        {rows, rest} = Store.review({:list, page})
        html(conn, View.reviews(rows, page, rest != []))

      _ ->
        send_resp(conn, 400, "Invalid page")
    end
  end

  defp page(conn, token, "/review/" <> id) when byte_size(id) == 32 do
    case Store.review({:details, id}) do
      nil -> send_resp(conn, 404, "Attempt not found")
      result -> html(conn, View.result(result, token))
    end
  end

  defp page(conn, _, _), do: send_resp(conn, 404, "Attempt not found")

  defp submit(conn, path, token, form) do
    with %{"csrf" => ^token} <- form,
         op when op != :invalid <- action(path, Map.delete(form, "csrf")) do
      case Store.review(op) do
        {:ok, _} ->
          redirect(conn, path)

        true ->
          redirect(conn, path)

        :references_required ->
          error(
            conn,
            422,
            "This task supplies another task. Save independent checks and select a result, or provide both references via the CLI."
          )

        _ ->
          error(
            conn,
            409,
            "Nothing saved. Check the current decision, retention settings and result availability."
          )
      end
    else
      _ -> send_resp(conn, 403, "Forbidden")
    end
  end

  defp action("/review/" <> id, %{"checks" => text} = fields)
       when byte_size(id) == 32 and map_size(fields) == 1 and byte_size(text) <= 65_536 do
    if String.valid?(text) and String.trim(text) != "", do: {:evidence, id, text}, else: :invalid
  end

  defp action("/review/" <> id, %{"outcome" => outcome, "result" => kind} = fields)
       when byte_size(id) == 32 and map_size(fields) == 2 and outcome in ~w(verified failed) and
              kind in ["", "output", "changes"],
       do: {:decide, id, outcome, kind}

  defp action(_, _), do: :invalid

  defp error(conn, status, message), do: html(conn, View.review_error(message), status)

  defp html(conn, body, status \\ 200),
    do: conn |> put_resp_content_type("text/html") |> send_resp(status, body)
end
