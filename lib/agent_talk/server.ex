defmodule AgentTalk.Server do
  @behaviour Plug
  import Plug.Conn
  alias AgentTalk.{Project, Status}

  def init(opts), do: opts

  def call(%{method: "GET", request_path: "/status"} = conn, _) do
    body = Project.load!() |> Status.html()
    conn |> put_resp_content_type("text/html") |> send_resp(200, body)
  rescue
    error in ArgumentError ->
      conn |> put_resp_content_type("text/plain") |> send_resp(500, Exception.message(error))
  end

  def call(conn, _), do: send_resp(conn, 404, "Not found")
end
