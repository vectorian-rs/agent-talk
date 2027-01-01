defmodule AgentTalk.APITest do
  use ExUnit.Case
  alias AgentTalk.{History, Server}
  setup {Fixture, :scratch}
  @plan "/api/plans/demo/sample"

  defp get(path) do
    conn = Server.call(Plug.Test.conn(:get, "http://localhost" <> path), [])
    assert conn.status == 200, conn.resp_body
    JSON.decode!(conn.resp_body)
  end

  defp run(fields, status \\ 202) do
    conn =
      Plug.Test.conn(:post, "http://localhost/api/run", JSON.encode!(fields))
      |> Plug.Conn.put_req_header("origin", "http://localhost")

    response = Server.call(Plug.Conn.put_req_header(conn, "content-type", "application/json"), [])
    assert response.status == status, response.resp_body

    if status == 202 do
      %{"uuid" => uuid} = JSON.decode!(response.resp_body)

      Fixture.eventually(fn ->
        case get("/api/run/" <> uuid) do
          %{"status" => "NotYet"} -> nil
          %{"status" => "Done", "attempt_id" => id} -> id
        end
      end)
    end
  end

  test "approve one task, follow the recorded failure and retry in place", %{tmp_dir: root} do
    Fixture.copy(root)
    path = System.fetch_env!("PATH")
    pi = Path.expand("test/fixtures/pi")
    System.put_env("PATH", "#{root}:#{pi}:/usr/bin:/bin")
    old = System.get_env("PI_CODING_AGENT_DIR")
    System.put_env("PI_CODING_AGENT_DIR", root)

    on_exit(fn ->
      System.put_env("PATH", path)

      if old,
        do: System.put_env("PI_CODING_AGENT_DIR", old),
        else: System.delete_env("PI_CODING_AGENT_DIR")
    end)

    File.cd!(root, fn ->
      File.write!(
        "agent-talk.toml",
        """
        \n[tasks.implement]
        prompt = "Edit 🐥"
        [tasks.review-code]
        prompt = "Check"
        """,
        [:append]
      )

      for file <- ~w(AGENTS.md agent-talk/stack.md agent-talk/spec-demo.md),
          do: File.write!(file, "context")

      File.write!("mise.toml", "[tasks.verify]\nrun='false'")
      File.write!("mise", "#!/bin/sh\necho 'Missing <version>'\nexit 2\n")
      File.chmod!("mise", 0o700)
      dir = "agent-talk/execution-plans/demo"
      File.mkdir_p!(dir)

      File.write!("#{dir}/01-example.toml", """
      [plan]
      id='sample'
      goal='Demo'
      requirements=[]
      acceptance=['test']
      [workflows.build]
      uses='develop'
      write_paths={implement=['drafts/']}
      [workflows.integrate]
      """)

      assert [%{"spec" => "demo", "plans" => [%{"id" => "sample", "goal" => "Demo"}]}] =
               get("/api/plans")

      tasks = Map.new(get(@plan)["tasks"], &{&1["id"], &1})
      first = tasks["build.implement"]
      assert first["input"]["markdown"] =~ "Edit 🐥"
      assert first["preview"] != first["input"]["sha256"]
      assert tasks["build.verify"]["depends_on"] == ["build.implement"]
      assert tasks["integrate.verify"]["preview"]
      refute File.exists?(".agent-talk.sqlite3")

      start = %{spec: "demo", plan: "sample", task: first["id"], preview: first["preview"]}
      id = run(start)
      assert [%{id: ^id}] = History.list(root)
      attempt = get("/api/attempts/#{id}")
      assert attempt["assembled"] == first["input"]["markdown"]
      assert attempt["task"] == start.task
      assert attempt["verdict"] == "OK"
      run_id = attempt["plan_run_id"]
      path = @plan <> "?plan_run_id=#{run_id}"
      next = get(path)
      assert next["next"] == "build.verify"
      [verify] = Enum.filter(next["tasks"], & &1["preview"])

      check =
        Map.merge(start, %{plan_run_id: run_id, task: verify["id"], preview: verify["preview"]})

      run(%{check | task: "build.review-code"}, 422)
      run(%{check | plan_run_id: run_id + 1}, 422)
      run(%{check | preview: start.preview}, 422)
      run(Map.put(check, :feedback, "invented"), 400)
      assert [%{id: ^id}] = History.list(root)

      failure = run(check)
      assert %{"verdict" => "ERR", "output" => findings} = get("/api/attempts/#{failure}")
      assert findings == "Missing <version>\n"
      correction = get(path)
      assert correction["feedback"] == findings
      assert List.last(correction["attempts"])["verdict"] == "ERR"
      [retry] = Enum.filter(correction["tasks"], & &1["preview"])
      assert retry["id"] == start.task
      assert retry["input"]["markdown"] =~ findings
      assert Enum.find(correction["tasks"], &(&1["id"] == "build.review-code"))["blocked"]
      run(check, 422)
      retry_id = run(%{check | task: start.task, preview: retry["preview"]})
      result = get("/api/attempts/#{retry_id}")
      assert result["plan_run_id"] == run_id
      assert result["worktree"] == attempt["worktree"]
      assert result["feedback"] == findings
      assert result["trigger"] == failure
      assert File.read!("drafts/report") == "updated\nupdated\n"
      assert length(History.list(root)) == 3

      other = get("/api/attempts/#{run(start)}")["plan_run_id"]
      assert other != run_id
      assert get(@plan <> "?plan_run_id=#{other}")["next"] == check.task
      run(%{check | plan_run_id: other}, 422)
      assert length(History.list(root)) == 4
    end)
  end
end
