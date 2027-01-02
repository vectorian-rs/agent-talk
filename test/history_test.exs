defmodule AgentTalk.HistoryTest do
  use ExUnit.Case, async: true
  alias AgentTalk.History
  alias Exqlite.Sqlite3, as: DB
  setup {Fixture, :scratch}

  test "merged command records survive reads and repeated schema initialization", %{tmp_dir: root} do
    {:ok, db} = DB.open(Path.join(root, ".agent-talk.sqlite3"))

    :ok =
      DB.execute(db, """
       BEGIN IMMEDIATE;
       CREATE TABLE IF NOT EXISTS content (
         hash TEXT PRIMARY KEY, data BLOB NOT NULL, size_bytes INTEGER NOT NULL
       );
       CREATE TABLE IF NOT EXISTS workflow_runs (
         id INTEGER PRIMARY KEY, workflow TEXT NOT NULL, started_at TEXT NOT NULL,
         worktree TEXT NOT NULL, definition_hash TEXT NOT NULL REFERENCES content(hash)
       );
       CREATE TABLE IF NOT EXISTS executions (
         id INTEGER PRIMARY KEY, workflow_run_id INTEGER NOT NULL REFERENCES workflow_runs(id),
         task TEXT NOT NULL, loop_count INTEGER NOT NULL DEFAULT 1, started_at TEXT NOT NULL,
         definition_hash TEXT NOT NULL REFERENCES content(hash), command TEXT NOT NULL,
         execution_status TEXT NOT NULL DEFAULT 'running', verdict TEXT, reason TEXT,
         exit_code INTEGER, elapsed_ms INTEGER, files_changed TEXT, output_hash TEXT REFERENCES content(hash)
       );

      INSERT INTO content VALUES ('#{hash("{}")}',X'7B7D',2);
      INSERT INTO workflow_runs VALUES(8,'old','then','here','#{hash("{}")}');
      INSERT INTO executions VALUES(12,8,'check',1,'later','#{hash("{}")}','["mise"]','completed','ERR',NULL,7,10,'','#{hash("{}")}');
      COMMIT;
      """)

    :ok = DB.close(db)
    assert [%{id: 12}] = History.list(root)
    assert History.plan_activity(root) == %{}

    assert %{run: 8, output: "{}", code: 7, plan: nil, input_tokens: nil} =
             old = History.get(root, 12)

    for id <- 13..14 do
      assert ^id =
               History.record!(root, "w", "t", %{}, %{"command" => ["mise"]}, fn ->
                 {"failed to execute", nil, "missing", "", 3, ""}
               end)

      assert %{status: "failed to execute", verdict: "ERR", count: 1, trigger: nil} =
               History.get(root, id)

      assert History.get(root, 12) == old
    end

    assert Enum.map(History.list(root), & &1.id) == [14, 13, 12]
  end

  defp hash(data), do: Base.encode16(:crypto.hash(:sha256, data), case: :lower)

  test "reopen exact snapshots, ordered prompts and linked failures independent of disk", %{
    tmp_dir: root
  } do
    path = Path.join(root, "prompt.md")
    File.write!(path, "<shared>\r\n")
    prompts = ["first", File.read!(path)]

    files = %{
      "project" => "settings",
      "tasks" => "pinned tasks",
      "workflows" => "pinned workflows",
      "idea" => "idea",
      "spec" => "spec",
      "stack" => "stack"
    }

    plan = %{
      project: "demo",
      spec: "mvp",
      id: "story",
      revision: "plan\n",
      files: files,
      workflows: %{"build" => %{"steps" => ["write", "check"]}},
      tasks: %{"build.write" => %{"model" => "test"}, "build.check" => %{"command" => ["mise"]}}
    }

    run = History.start_plan!(root, plan)

    input = %{
      prompts: prompts,
      manifest: "[{\"offset\":0}]",
      assembled: "one",
      feedback: "A",
      worktree: "branch"
    }

    result = %{
      status: "completed",
      verdict: "ERR",
      output: <<0, 255>>,
      trace: "read",
      diff: "+hello",
      ms: 14,
      changes: "modified file"
    }

    first = History.record_plan!(root, run, "build", "write", input, fn -> result end)
    File.write!(path, "changed")

    second =
      History.record_plan!(
        root,
        run,
        "build",
        "write",
        Map.merge(input, %{trigger: first, feedback: "B", assembled: "two"}),
        fn -> %{result | verdict: "OK"} |> Map.put(:input_tokens, 12) end
      )

    File.rm!(path)
    a = History.get(root, first)
    b = History.get(root, second)
    assert a == History.get(root, first)

    assert {a.plan.run, a.plan.project, a.plan.spec, a.plan.id, a.plan.revision} ==
             {run, "demo", "mvp", "story", plan.revision}

    assert JSON.decode!(a.plan.task_definitions["build.check"]) == plan.tasks["build.check"]
    assert JSON.decode!(a.plan.workflow_definitions["build"]) == plan.workflows["build"]
    assert a.plan.files == files and b.plan == a.plan
    assert a.plan.start <= a.start and a.start <= a.time and a.worktree == "branch"
    assert {a.count, a.trigger, b.count, b.trigger} == {1, nil, 2, first}
    assert a.prompts == prompts and b.prompts == prompts
    assert a.prompt_hashes == Enum.map(prompts, &hash/1) and a.prompt_hashes == b.prompt_hashes
    assert {a.assembled, b.assembled, a.feedback, b.feedback} == {"one", "two", "A", "B"}
    assert a.manifest == input.manifest and a.assembled_hash != b.assembled_hash
    assert Map.take(a, Map.keys(result)) == result
    assert a.input_tokens == nil and b.input_tokens == 12 and b.output_tokens == nil
    assert b.verdict == "OK"
    {:ok, db} = DB.open(Path.join(root, ".agent-talk.sqlite3"), mode: :readonly)
    {:ok, stmt} = DB.prepare(db, "SELECT count(*) FROM content WHERE data=?")
    :ok = DB.bind(stmt, [{:blob, List.last(prompts)}])
    assert {:ok, [[1]]} = DB.fetch_all(db, stmt)
    DB.release(db, stmt)
    DB.close(db)
    next = History.start_plan!(root, put_in(plan.tasks["build.write"]["model"], "different"))

    fresh =
      History.record_plan!(root, next, "build", "write", %{}, fn -> result end)
      |> then(&History.get(root, &1))

    assert fresh.count == 1 and fresh.trigger == nil
    assert fresh.plan.tasks["build.write"] != a.plan.tasks["build.write"]
    assert fresh.plan.tasks["build.check"] == a.plan.tasks["build.check"]

    for trigger <- [nil, second, fresh.id] do
      assert_raise ArgumentError, fn ->
        History.record_plan!(root, run, "build", "write", %{trigger: trigger}, fn -> flunk() end)
      end
    end

    check =
      History.record_plan!(root, run, "build", "check", input, fn ->
        {"completed", 1, nil, "failed", 1, ""}
      end)

    assert %{count: 1, trigger: nil, verdict: "ERR"} = History.get(root, check)

    third =
      History.record_plan!(root, run, "build", "write", Map.put(input, :trigger, check), fn ->
        result
      end)

    assert %{count: 3, trigger: ^check} = History.get(root, third)
    assert History.plan_activity(root) == %{}

    local = %{plan | project: root}

    for _ <- 1..2 do
      id = History.start_plan!(root, local)

      History.record_plan!(root, id, "build", "write", %{}, fn ->
        assert %{{"mvp", "story"} => %{run: ^id, status: "running"}} = History.plan_activity(root)
        result
      end)
    end

    assert %{{"mvp", "story"} => %{runs: 2, attempts: 2, status: "completed"}} =
             History.plan_activity(root)
  end
end
