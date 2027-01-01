defmodule AgentTalk.ServerTest do
  use ExUnit.Case
  import Plug.Conn
  alias AgentTalk.Server
  @moduletag :tmp_dir

  defp listen do
    opts = [plug: Server, ip: {127, 0, 0, 1}, port: 0, startup_log: false]
    pid = start_supervised!({Bandit, opts}, id: :http)
    {:ok, {_, port}} = ThousandIsland.listener_info(pid)
    "http://127.0.0.1:#{port}"
  end

  defp get(url) do
    {:ok, {{_, 200, _}, _, body}} = :httpc.request(:get, {url, []}, [], body_format: :binary)
    body
  end

  test "loopback JSON and browser share approvals and durable history", %{tmp_dir: root} do
    Fixture.copy(root)
    Mix.ensure_application!(:inets)
    path = System.fetch_env!("PATH")
    System.put_env("PATH", root <> ":/usr/bin:/bin")
    on_exit(fn -> System.put_env("PATH", path) end)

    File.cd!(root, fn ->
      File.write!("mise.toml", "[tasks.verify]\nrun='echo checked'")
      File.write!("mise", "#!/bin/sh\necho checked\n")
      File.chmod!("mise", 0o700)
      url = listen()
      project = get(url <> "/api/project") |> JSON.decode!()
      assert get(url <> "/api/plans") == "[]"
      refute File.exists?(".agent-talk.sqlite3")

      [preview] =
        for phase <- project["phases"],
            workflow <- phase["workflows"],
            workflow["id"] == "integrate",
            task <- workflow["tasks"],
            task["id"] == "verify",
            do: task["preview"]

      approval = %{workflow: "integrate", task: "verify", preview: preview}

      request =
        {url <> "/api/run", [{~c"origin", to_charlist(url)}], ~c"application/json",
         JSON.encode!(approval)}

      assert {:ok, {{_, 200, _}, _, body}} =
               :httpc.request(:post, request, [], body_format: :binary)

      assert %{"attempt_id" => id} = JSON.decode!(body)
      attempt = get(url <> "/api/attempts/#{id}") |> JSON.decode!()
      assert %{"id" => ^id, "verdict" => "OK", "output" => "checked\n"} = attempt
      assert get(url <> "/attempts") =~ "/attempts/#{id}"
      stop_supervised!(:http)
      url = listen()
      assert JSON.decode!(get(url <> "/api/attempts/#{id}")) == attempt
      page = get(url <> "/attempts/#{id}")
      assert page =~ attempt["output"] and page =~ attempt["output_hash"]
      assert get(url <> "/status") =~ preview

      form =
        {url <> "/run", [{~c"origin", to_charlist(url)}], ~c"application/x-www-form-urlencoded",
         URI.encode_query(approval)}

      assert {:ok, {{_, 303, _}, headers, _}} =
               :httpc.request(:post, form, [autoredirect: false], [])

      {_, location} = List.keyfind(headers, ~c"location", 0)
      second = get(url <> "/api#{location}") |> JSON.decode!()
      assert second["id"] != id and second["output"] == attempt["output"]
    end)
  end

  test "reject nonlocal, ambiguous and extended approvals before execution", %{tmp_dir: root} do
    File.cd!(root, fn ->
      body = ~s({"workflow":"integrate","task":"verify","preview":"digest"})

      post = fn data ->
        Plug.Test.conn(:post, "http://localhost/api/run", data)
        |> put_req_header("content-type", "application/json")
        |> put_req_header("origin", "http://localhost")
      end

      conn = post.(body)

      for bad <- [
            %{conn | remote_ip: {192, 0, 2, 1}},
            %{conn | host: "other"},
            delete_req_header(conn, "origin"),
            put_req_header(conn, "origin", "https://other.example")
          ] do
        assert Server.call(bad, []).status == 403
      end

      for data <- [
            "{",
            "[]",
            body <> body,
            String.replace(body, "{", ~s({"preview":"bad",)),
            String.replace(body, "{", ~s({"command":"raw",)),
            String.replace(body, "{", ~s({"root":"/",))
          ] do
        assert Server.call(post.(data), []).status == 400
      end

      refute File.exists?(".agent-talk.sqlite3")
    end)
  end
end
