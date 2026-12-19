defmodule AgentTalk.Review do
  @moduledoc "Local review forms. Never accept API credentials or dispatch execution requests."
  import Plug.Conn
  alias AgentTalk.{Store, View}

  @cookie "agent_talk_review"
  @options [path: "/review", http_only: true, same_site: "Strict"]
  import AgentTalk.Browser, only: [csrf: 2, redirect: 2]

  def call(conn), do: AgentTalk.Browser.call(conn, @cookie, &page/3, &submit/4)

  defp page(conn, session, "/review") do
    case View.filters(conn.query_string) do
      {"", "", page} ->
        case Store.review(session, {:list, page}) do
          :unauthorized ->
            html(conn, View.sign_in())

          {rows, rest} ->
            html(conn, View.reviews(rows, page, rest != [], csrf(session, "/review")))
        end

      _ ->
        send_resp(conn, 400, "Invalid page")
    end
  end

  defp page(conn, session, "/review/" <> id) when byte_size(id) == 32 do
    case Store.review(session, {:details, id}) do
      :unauthorized -> signed_out(conn)
      nil -> send_resp(conn, 404, "Attempt not found")
      result -> html(conn, View.result(result, csrf(session, conn.request_path)))
    end
  end

  defp page(conn, _, _), do: send_resp(conn, 404, "Attempt not found")

  defp submit(conn, "/review", _, %{"code" => code} = form) when map_size(form) == 1 do
    case Store.review(String.trim(code), :login) do
      {:ok, session} -> conn |> put_resp_cookie(@cookie, session, @options) |> redirect("/review")
      _ -> html(conn, View.sign_in("Invalid or expired code."), 403)
    end
  end

  defp submit(conn, path, session, form) do
    with %{"csrf" => token} <- form,
         true <- token == csrf(session, path),
         op when op != :invalid <- action(path, Map.delete(form, "csrf")) do
      case Store.review(session, op) do
        :unauthorized ->
          signed_out(conn)

        :ok ->
          conn |> delete_resp_cookie(@cookie, @options) |> redirect("/review")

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

  defp action("/review", %{"logout" => "1"} = fields) when map_size(fields) == 1, do: :logout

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

  defp signed_out(conn),
    do: html(conn, View.sign_in("Sign in again to review this attempt."), 401)

  defp html(conn, body, status \\ 200),
    do: conn |> put_resp_content_type("text/html") |> send_resp(status, body)
end
