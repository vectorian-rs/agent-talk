defmodule AgentTalk.ServerTest do
  use ExUnit.Case
  import Plug.Conn
  alias AgentTalk.Server
  setup {Fixture, :scratch}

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

      File.write!(
        "mise",
        "#!/bin/sh\nwhile [ ! -f release ]; do sleep 0.05; done\necho checked\n"
      )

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

      assert {:ok, {{_, 202, _}, headers, body}} =
               :httpc.request(:post, request, [timeout: 3000], body_format: :binary)

      assert %{"uuid" => uuid} = JSON.decode!(body)
      assert uuid =~ ~r/^[a-f0-9]{8}-[a-f0-9]{4}-4[a-f0-9]{3}-[89ab][a-f0-9]{3}-[a-f0-9]{12}$/
      poll = "/api/run/" <> uuid
      assert {~c"location", to_charlist(poll)} in headers

      try do
        assert JSON.decode!(get(url <> poll)) == %{"status" => "NotYet"}
        assert {:ok, {{_, 409, _}, _, _}} = :httpc.request(:post, request, [], [])
        assert get(url <> "/attempts/1") =~ "Running"
        assert :busy == AgentTalk.History.recover(root)
      after
        File.touch!("release")
      end

      id = Fixture.eventually(fn -> JSON.decode!(get(url <> poll))["attempt_id"] end)
      assert id == 1
      attempt = get(url <> "/api/attempts/#{id}") |> JSON.decode!()
      assert %{"id" => ^id, "verdict" => "OK", "output" => "checked\n"} = attempt
      assert get(url <> "/attempts") =~ "/attempts/#{id}"
      stop_supervised!(:http)
      url = listen()
      assert JSON.decode!(get(url <> poll)) == %{"status" => "Done", "attempt_id" => id}
      assert JSON.decode!(get(url <> "/api/attempts/#{id}")) == attempt
      page = get(url <> "/attempts/#{id}")
      assert page =~ attempt["output"] and page =~ attempt["output_hash"]
      assert get(url <> "/status") =~ preview
      assert get(url <> "/ui/phases?phase=build&workflow=integrate") =~ preview

      form =
        {url <> "/ui/run", [{~c"origin", to_charlist(url)}],
         ~c"application/x-www-form-urlencoded", URI.encode_query(approval)}

      File.rm!("release")

      assert {:ok, {{_, 303, _}, headers, _}} =
               :httpc.request(:post, form, [autoredirect: false, timeout: 3000], [])

      {_, location} = List.keyfind(headers, ~c"location", 0)
      assert "/ui/attempts/" <> attempt_id = to_string(location)

      try do
        assert {:ok, {{_, 200, _}, response_headers, _}} =
                 :httpc.request(url <> to_string(location))

        assert {~c"refresh", ~c"2"} in response_headers
      after
        File.touch!("release")
      end

      second =
        Fixture.eventually(fn ->
          result = get(url <> "/api/attempts/" <> attempt_id) |> JSON.decode!()
          if result["verdict"], do: result
        end)

      assert second["id"] != id and second["output"] == attempt["output"]
    end)
  end

  test "interrupted work is terminal without replay, including after server restart", %{
    tmp_dir: root
  } do
    Fixture.copy(root)

    File.cd!(root, fn ->
      File.write!("mise.toml", "[tasks.verify]\nrun='false'")
      {definition, task} = AgentTalk.Plan.command!(root, "integrate", "verify")
      started = fn uuid, id -> send(self(), {uuid, id}) end

      record = fn callback ->
        AgentTalk.History.record!(root, "integrate", "verify", definition, task, callback, fn ->
          exit(:crash)
        end)
      end

      assert record.(started) == 1
      assert_received {first, 1}
      assert AgentTalk.API.poll(first) == %{status: "Done", attempt_id: 1}
      assert %{verdict: "ERR", status: "interrupted"} = AgentTalk.API.attempt(1)

      # Simulate the server exiting just after the start transaction committed.
      assert catch_exit(
               record.(fn uuid, id ->
                 started.(uuid, id)
                 exit(:shutdown)
               end)
             ) == :shutdown

      assert_received {second, 2}
      refute second == first
      assert AgentTalk.API.poll(second) == %{status: "NotYet"}
      listen()
      assert AgentTalk.API.poll(second) == %{status: "Done", attempt_id: 2}
      assert %{verdict: "ERR", status: "interrupted"} = AgentTalk.API.attempt(2)
      assert length(AgentTalk.History.list(root)) == 2
    end)
  end

  test "a killed worker reaches Done without a server restart or a replay", %{tmp_dir: root} do
    Fixture.copy(root)
    File.write!(Path.join(root, "mise.toml"), "[tasks.verify]\nrun='false'")
    {definition, task} = AgentTalk.Plan.command!(root, "integrate", "verify")
    caller = self()

    {worker, ref} =
      spawn_monitor(fn ->
        started = fn uuid, id ->
          AgentTalk.History.watch_submission(root, uuid)
          send(caller, {uuid, id})
        end

        AgentTalk.History.record!(root, "integrate", "verify", definition, task, started, fn ->
          Process.exit(self(), :kill)
        end)
      end)

    assert_receive {uuid, 1}, 2000
    assert_receive {:DOWN, ^ref, :process, ^worker, :killed}, 2000

    Fixture.eventually(fn ->
      AgentTalk.History.poll(root, uuid) == %{status: "Done", attempt_id: 1}
    end)

    assert [%{verdict: "ERR", status: "interrupted"}] = AgentTalk.History.list(root)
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

      assert Server.call(post.(String.replace(body, ~s("digest"), "null")), []).status == 400
      unknown = Plug.Test.conn(:get, "http://localhost/api/run/unknown")
      assert Server.call(unknown, []).status == 404
      refute File.exists?(".agent-talk.sqlite3")
    end)
  end
end
