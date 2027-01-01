defmodule AgentTalk.TaskRunTest do
  use ExUnit.Case
  import Plug.Conn
  alias AgentTalk.{Command, History, Plan, Server}

  setup {Fixture, :scratch}
  @origin "http://127.0.0.1:4000"

  setup %{tmp_dir: root} do
    Fixture.copy(root)
    File.write!(Path.join(root, "mise.toml"), "[tasks.verify]\nrun = 'false'")
    path = System.fetch_env!("PATH")
    System.put_env("PATH", root <> ":" <> path)
    on_exit(fn -> System.put_env("PATH", path) end)
    :ok
  end

  defp mise(root, script) do
    path = Path.join(root, "mise")
    File.write!(path, "#!/usr/bin/env elixir\n" <> script)
    File.chmod!(path, 0o700)
  end

  defp post(params \\ approval(), origin \\ @origin) do
    Plug.Test.conn(:post, origin <> "/run", URI.encode_query(params))
    |> put_req_header("content-type", "application/x-www-form-urlencoded")
    |> put_req_header("origin", origin)
  end

  defp get(path), do: Plug.Test.conn(:get, @origin <> path) |> Server.call([])

  test "only a local same-origin form can select the first command", %{tmp_dir: root} do
    File.cd!(root, fn ->
      assert get("/status").resp_body =~ ~r/integrate.*name="task" value="verify".*Run task/s
      assert get("/run").status == 404

      for conn <- [
            delete_req_header(post(), "origin"),
            put_req_header(post(), "origin", "null"),
            put_req_header(post(), "origin", "http://127.0.0.1:5000"),
            post(approval(), "http://attacker.example"),
            %{post() | req_headers: [{"host", "attacker.example"} | post().req_headers]},
            %{post() | remote_ip: {10, 0, 0, 1}}
          ] do
        assert Server.call(conn, []).status == 403
      end

      assert Server.call(post(approval() ++ [args: "extra"]), []).status == 400

      for {workflow, task} <- [
            develop: "verify",
            develop: "implement",
            deploy: "rollback",
            unknown: "verify",
            integrate: "unknown"
          ] do
        response =
          Server.call(post(workflow: workflow, task: task, preview: approval()[:preview]), [])

        assert response.status == 422
        assert response.resp_body in ["Not a ready command task", "Unknown workflow"]
      end

      refute File.exists?(".agent-talk.sqlite3")
    end)
  end

  defp approval do
    page = get("/status").resp_body

    [_, digest] =
      Regex.run(~r/name="workflow" value="integrate".*?name="preview" value="(\w+)"/s, page)

    [workflow: "integrate", task: "verify", preview: digest]
  end

  test "identical commands in another worktree require fresh approval", %{tmp_dir: root} do
    mise(root, ~s|File.write!("runs", "x", [:append])|)

    [a, b] =
      for name <- ~w(a b) do
        dir = Path.join(root, name)
        File.mkdir!(dir)
        Fixture.copy(dir)
        File.cp!(Path.join(root, "mise.toml"), Path.join(dir, "mise.toml"))
        dir
      end

    old = File.cd!(a, &approval/0)

    File.cd!(b, fn ->
      assert Server.call(post(old), []).status == 422
      refute File.exists?("runs")
      assert History.list(b) == []
      assert Fixture.await_form(Server.call(post(approval()), [])).status == 303
      assert File.read!("runs") == "x"
      assert [%{verdict: "OK"}] = History.list(b)
    end)
  end

  test "a stale command approval cannot authorize a different task or mise file", %{tmp_dir: root} do
    mise(root, ~s|File.touch!("launched")|)

    File.cd!(root, fn ->
      File.mkdir!("backend")
      File.write!("backend/mise.toml", "[tasks.verify]\nrun='true'\n[tasks.other]\nrun='true'")
      File.write!("agent-talk.toml", "\n[workflows.integrate]\ndirectory='backend'", [:append])

      for {path, change} <- [
            {"agent-talk.toml", "\n[tasks.verify]\ncommand=['mise','run','other']"},
            {"backend/mise.toml", "[tasks.other]\nrun='false'"},
            {"mise.toml", "[tasks.verify]\nrun='true'"}
          ] do
        old = approval()
        File.write!(path, change, if(path == "agent-talk.toml", do: [:append], else: []))
        response = Server.call(post(old), [])
        assert response.status == 422
        assert response.resp_body =~ "Command changed"
        refute File.exists?("launched")
        assert History.list(root) == []
      end

      assert Server.call(post(workflow: "integrate", task: "verify"), []).status == 400
      fresh = approval()
      assert Server.call(post(fresh ++ [preview: fresh[:preview]]), []).status == 400
      assert Fixture.await_form(Server.call(post(fresh), [])).status == 303
      assert File.exists?("launched")
    end)
  end

  test "component invocation, binary evidence, changes and repeatable GET", %{tmp_dir: root} do
    mise(root, ~S"""
    ["-C", "backend", "run", "verify"] = System.argv()
    File.cd!("backend")
    File.write!("runs", "x", [:append])
    unless File.exists?("required") do
      :io.setopts(:standard_error, encoding: :latin1)
      IO.binwrite(:stderr, "<missing>&" <> <<0,255>>)
      System.halt(7)
    end
    """)

    File.cd!(root, fn ->
      File.mkdir!("backend")
      File.write!("backend/mise.toml", "[tasks.verify]\nrun = 'test -f required'")
      File.write!("agent-talk.toml", "\n[workflows.integrate]\ndirectory = 'backend'", [:append])
      File.touch!("unrelated")
      assert %{status: 303} = response = Fixture.await_form(Server.call(post(), []))
      [location] = get_resp_header(response, "location")
      html = get(location).resp_body
      assert html =~ "integrate.verify · ERR"
      assert html =~ "mise -C backend run verify"
      assert html =~ "&lt;missing&gt;&amp;"
      refute html =~ "<missing>"
      assert get(location).resp_body == html
      assert File.read!("backend/runs") == "x"
      result = History.get(root, 1)
      assert result.code == 7 and result.count == 1 and result.ms > 0
      assert result.output == "<missing>&" <> <<0, 255>>
      assert result.changes == "created backend/runs"
      File.touch!("backend/required")
      assert Fixture.await_form(Server.call(post(), [])).status == 303
      assert get("/attempts/2").resp_body =~ "integrate.verify · OK"
      assert History.get(root, 2).changes == "modified backend/runs"
      File.rm!("agent-talk.toml")
      assert get(location).resp_body == html
    end)
  end

  test "starts are visible to another connection before launch and failed launches finish", %{
    tmp_dir: root
  } do
    {definition, task} = Plan.command!(root, "integrate", "verify")

    History.record!(root, "integrate", "verify", definition, task, fn ->
      assert %{
               workflow: "integrate",
               task: "verify",
               count: 1,
               verdict: nil,
               start: start,
               time: time
             } = History.get(root, 1)

      assert start <= time
      {"completed", 0, nil, "", 1, ""}
    end)

    System.put_env("PATH", root)
    assert Command.run!(root, "integrate", "verify") == 2
    assert %{verdict: "ERR", code: nil, reason: "mise not found" <> _} = History.get(root, 2)

    {:ok, db} = Exqlite.Sqlite3.open(Path.join(root, ".agent-talk.sqlite3"), mode: :readonly)
    on_exit(fn -> Exqlite.Sqlite3.close(db) end)

    {:ok, statement} =
      Exqlite.Sqlite3.prepare(db, """
      SELECT hash, size_bytes, count(*) FROM content JOIN executions ON hash=output_hash GROUP BY hash
      """)

    hash = :crypto.hash(:sha256, "") |> Base.encode16(case: :lower)
    assert {:ok, [[^hash, 0, 2]]} = Exqlite.Sqlite3.fetch_all(db, statement)
    Exqlite.Sqlite3.release(db, statement)
  end

  test "a supervisor launch error is recorded without a child exit code", %{tmp_dir: root} do
    File.cd!(root, fn ->
      File.write!("mise", "echo unexpected > launched\n")
      File.chmod!("mise", 0o700)
      assert Fixture.await_form(Server.call(post(), [])).status == 303
      refute File.exists?("launched")
      assert %{verdict: "ERR", code: nil, reason: reason} = History.get(root, 1)
      assert reason =~ "Exec format error"
      assert get("/attempts/1").resp_body =~ "Exec format error"
    end)
  end

  test "timeout stops child commands and keeps partial output", %{tmp_dir: root} do
    mise(root, ~S"""
    port = Port.open({:spawn_executable, System.find_executable("elixir")},
      [:binary, args: ["--erl", "+S 1", "listener.exs"]])
    receive do
      {^port, {:data, line}} ->
        {:ok, socket} = :gen_tcp.connect({127,0,0,1}, String.to_integer(String.trim(line)), [])
        :gen_tcp.close(socket)
        IO.write(line)
    end
    Process.sleep(:infinity)
    """)

    File.cp!("test/fixtures/listener_helper.exs", Path.join(root, "listener.exs"))

    File.write!(Path.join(root, "agent-talk.toml"), "\n[tasks.verify]\ntimeout_seconds = 2", [
      :append
    ])

    id = Command.run!(root, "integrate", "verify")

    assert %{verdict: "ERR", reason: "Task timed out", code: nil, ms: ms, output: output} =
             History.get(root, id)

    assert ms in 1900..5000
    port = String.to_integer(String.trim(output))
    assert {:error, :econnrefused} = :gen_tcp.connect({127, 0, 0, 1}, port, [], 500)
  end

  test "mise cannot override the selected component directory", %{tmp_dir: root} do
    mise(root, ~s|File.touch!("launched")|)

    File.cd!(root, fn ->
      File.mkdir!("backend")
      File.write!("agent-talk.toml", "\n[workflows.integrate]\ndirectory = 'backend'", [:append])

      for override <- [
            "[tasks.verify]\ndir = '/tmp'\nrun = 'pwd'",
            "[task_config]\ndir = '..'\n[tasks.verify]\nrun = 'pwd'"
          ] do
        File.write!("backend/mise.toml", override)

        response = Server.call(post(workflow: "integrate", task: "verify", preview: "bad"), [])
        assert response.status == 422
        assert response.resp_body =~ "overrides the workflow directory"

        refute File.exists?("launched")
        refute File.exists?(".agent-talk.sqlite3")
      end
    end)
  end

  test "overlapping requests cannot share a worktree or its changes", %{tmp_dir: root} do
    mise(root, ~S"""
    if File.exists?("started") do
      File.touch!("second")
    else
      File.touch!("started")
      Enum.find(1..500, fn _ -> Process.sleep(20); File.exists?("release") end)
    end
    """)

    File.cd!(root, fn ->
      first = Task.async(fn -> Fixture.await_form(Server.call(post(), [])) end)

      try do
        assert Enum.find(1..250, fn _ ->
                 Process.sleep(20)
                 File.exists?("started")
               end)

        assert Server.call(post(), []).status == 409
      after
        File.touch!("release")
        assert Task.await(first).status == 303
      end

      refute File.exists?("second")
      refute History.get(root, 2)
      assert Fixture.await_form(Server.call(post(), [])).status == 303
      assert History.get(root, 2).changes == "created second"
    end)
  end

  test "no command bypasses preview validation", %{tmp_dir: root} do
    config = Path.join(root, "agent-talk.toml")
    original = File.read!(config)

    for suffix <- [
          "[tasks.verify]\ncommand = ['mix','test']",
          "[tasks.verify]\ncommand = ['mise','exec','verify']",
          "[workflows.integrate]\ndirectory = '..'"
        ] do
      File.write!(config, original <> "\n" <> suffix)
      assert_raise ArgumentError, fn -> Plan.command!(root, "integrate", "verify") end
    end

    File.write!(config, original)
    File.write!(Path.join(root, "mise.toml"), "[tasks.other]\nrun = 'false'")

    assert_raise ArgumentError, ~r/missing task/, fn ->
      Plan.command!(root, "integrate", "verify")
    end
  end
end
