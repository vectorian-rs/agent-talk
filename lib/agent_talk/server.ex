defmodule AgentTalk.Server do
  @behaviour Plug
  import Plug.Conn
  alias AgentTalk.{Plan, Project, Status}

  def init(opts), do: opts

  def call(%{method: "GET", request_path: "/status"} = conn, _) do
    body = Project.load!() |> Status.html()
    conn |> put_resp_content_type("text/html") |> send_resp(200, body)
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

  def call(conn, _), do: send_resp(conn, 404, "Not found")

  defp plans(conn, root, status, view) do
    conn |> put_resp_content_type("text/html") |> send_resp(status, Status.plans(root, view))
  end
end
