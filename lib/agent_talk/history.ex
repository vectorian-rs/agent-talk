defmodule AgentTalk.History do
  alias AgentTalk.Content
  import AgentTalk.Content, only: [query: 3, store: 2, fetch: 2]
  alias Exqlite.Sqlite3, as: DB

  @filename ".agent-talk.sqlite3"
  @schema """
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
  CREATE TABLE IF NOT EXISTS submissions (
    uuid TEXT PRIMARY KEY, execution_id INTEGER UNIQUE NOT NULL REFERENCES executions(id)
  );
  CREATE TABLE IF NOT EXISTS plan_completions (
    project TEXT NOT NULL, spec TEXT NOT NULL, plan_id TEXT NOT NULL,
    plan_hash TEXT NOT NULL, revision TEXT NOT NULL, confirmed_at TEXT NOT NULL
  );
  CREATE TABLE IF NOT EXISTS plan_runs (
    id INTEGER PRIMARY KEY, project TEXT NOT NULL, spec TEXT NOT NULL, plan_id TEXT NOT NULL,
    started_at TEXT NOT NULL, revision_hash TEXT NOT NULL REFERENCES content(hash),
    files TEXT NOT NULL, workflows TEXT NOT NULL, tasks TEXT NOT NULL
  );
  CREATE TABLE IF NOT EXISTS plan_attempts (
    execution_id INTEGER PRIMARY KEY REFERENCES executions(id),
    plan_run_id INTEGER NOT NULL REFERENCES plan_runs(id),
    trigger_execution_id INTEGER REFERENCES executions(id), prompt_hashes TEXT,
    manifest_hash TEXT REFERENCES content(hash), assembled_hash TEXT REFERENCES content(hash),
    feedback_hash TEXT REFERENCES content(hash), trace_hash TEXT REFERENCES content(hash),
    diff_hash TEXT REFERENCES content(hash), input_tokens INTEGER, output_tokens INTEGER,
    cost REAL, currency TEXT, tool_calls INTEGER, approval_wait_ms INTEGER
  );
  CREATE INDEX IF NOT EXISTS attempts_by_plan ON plan_attempts(plan_run_id);
  """

  # A separate SQLite lock keeps committed history readable during the command.
  # Closing the connection releases it, including on server exit.
  def exclusive(root, fun) do
    database(root, @filename <> ".lock", 0, fn db ->
      case DB.execute(db, "BEGIN IMMEDIATE") do
        :ok -> fun.()
        {:error, "database is locked"} -> :busy
      end
    end)
  end

  @doc """
  Freeze a plan before recording attempts. Supply project, spec, id, revision bytes,
  named file bytes (settings, pins and applicable documents), and resolved maps
  keyed by workflow instance and qualified task name respectively.
  """
  def start_plan!(root, plan) do
    database(root, fn db ->
      :ok = DB.execute(db, @schema)

      [[run]] =
        query(
          db,
          """
          INSERT INTO plan_runs(project,spec,plan_id,started_at,revision_hash,files,workflows,tasks)
          VALUES(?,?,?,?,?,?,?,?) RETURNING id
          """,
          [
            plan.project,
            plan.spec,
            plan.id,
            now(),
            store(db, plan.revision),
            hashes(db, Map.get(plan, :files, %{}), &Function.identity/1),
            hashes(db, plan.workflows, &Content.definition/1),
            hashes(db, plan.tasks, &Content.definition/1)
          ]
        )

      :ok = DB.execute(db, "COMMIT")
      run
    end)
  end

  def record_completion!(root, spec, id, hash, revision) do
    database(root, fn db ->
      :ok = DB.execute(db, @schema)

      query(db, "INSERT INTO plan_completions VALUES(?,?,?,?,?,?)", [
        Path.expand(root),
        spec,
        id,
        hash,
        revision,
        now()
      ])

      :ok = DB.execute(db, "COMMIT")
    end)
  end

  def completion(root, spec, id, hash) do
    read(root, nil, fn db ->
      if table?(db, "plan_completions") do
        query(
          db,
          """
          SELECT revision,confirmed_at FROM plan_completions
          WHERE project=? AND spec=? AND plan_id=? AND plan_hash=? ORDER BY rowid DESC LIMIT 1
          """,
          [Path.expand(root), spec, id, hash]
        )
        |> List.first()
      end
    end)
  end

  def confirm_plan!(root, run, snapshot) do
    read(root, nil, fn db ->
      stored = plan(db, run)

      unless stored.spec == snapshot.spec and stored.id == snapshot.id and
               stored.project == snapshot.project and
               fetch(db, stored.revision_hash) == snapshot.revision and
               snapshots(db, stored.file_hashes) == snapshot.files and
               snapshots(db, stored.tasks) == encoded(snapshot.tasks) and
               snapshots(db, stored.workflows) == encoded(snapshot.workflows),
             do: raise(ArgumentError, "Plan run has changed")

      run
    end) || raise ArgumentError, "Missing plan run"
  end

  defp encoded(items), do: Map.new(items, fn {name, item} -> {name, Content.definition(item)} end)

  defp hashes(db, items, encode) do
    Map.new(items, fn {name, value} -> {name, store(db, encode.(value))} end) |> JSON.encode!()
  end

  def record!(root, workflow, name, definition, task, started \\ nil, execute) do
    record(root, started, execute, fn db ->
      workflow_run = workflow_run(db, workflow, root, store(db, Content.definition(definition)))
      execution(db, workflow_run, name, 1, store(db, Content.definition(task)), task["command"])
    end)
  end

  @doc """
  Record supplied evidence, without selecting or launching a task. Input accepts
  worktree, trigger, ordered prompt bytes (:prompts), manifest, assembled and feedback.
  The callback returns status, verdict, ms and any available output, changes,
  trace, diff, reason, code and usage. A new plan run starts counting from one.
  """
  def record_plan!(root, run, workflow, name, input, started \\ nil, execute) do
    record(root, started, execute, fn db ->
      plan = plan(db, run)
      workflow_hash = Map.fetch!(plan.workflows, workflow)
      task_hash = Map.fetch!(plan.tasks, workflow <> "." <> name)
      task = fetch(db, task_hash) |> JSON.decode!()
      worktree = Map.get(input, :worktree, root)
      count = attempt_number(db, run, workflow, name, input[:trigger])

      previous =
        query(
          db,
          """
          SELECT r.id FROM workflow_runs r JOIN executions e ON e.workflow_run_id=r.id
          JOIN plan_attempts a ON a.execution_id=e.id
          WHERE a.plan_run_id=? AND r.workflow=? AND r.worktree=? LIMIT 1
          """,
          [run, workflow, worktree]
        )

      workflow_run =
        case previous do
          [[id]] -> id
          [] -> workflow_run(db, workflow, worktree, workflow_hash)
        end

      id = execution(db, workflow_run, name, count, task_hash, task["command"])
      prompts = if input[:prompts], do: JSON.encode!(Enum.map(input.prompts, &store(db, &1)))

      query(
        db,
        """
        INSERT INTO plan_attempts(execution_id,plan_run_id,trigger_execution_id,prompt_hashes,
          manifest_hash,assembled_hash,feedback_hash) VALUES(?,?,?,?,?,?,?)
        """,
        [
          id,
          run,
          input[:trigger],
          prompts,
          store(db, input[:manifest]),
          store(db, input[:assembled]),
          store(db, input[:feedback])
        ]
      )

      id
    end)
  end

  defp attempt_number(db, run, workflow, name, trigger) do
    [[count, last]] =
      query(
        db,
        """
        SELECT count(*), max(e.id) FROM plan_attempts a JOIN executions e ON a.execution_id=e.id
        JOIN workflow_runs r ON r.id=e.workflow_run_id WHERE a.plan_run_id=? AND r.workflow=? AND e.task=?
        """,
        [run, workflow, name]
      )

    cond do
      count == 0 and is_nil(trigger) ->
        1

      count > 0 and is_integer(trigger) and trigger >= last and
          query(
            db,
            """
            SELECT 1 FROM plan_attempts a JOIN executions e ON a.execution_id=e.id
            WHERE a.plan_run_id=? AND e.id=? AND e.verdict='ERR'
            """,
            [run, trigger]
          ) == [[1]] ->
        count + 1

      true ->
        raise ArgumentError, "Only retries require a triggering failure in this plan run"
    end
  end

  defp workflow_run(db, workflow, worktree, hash) do
    [[run]] =
      query(
        db,
        """
        INSERT INTO workflow_runs(workflow, started_at, worktree, definition_hash)
        VALUES (?, ?, ?, ?) RETURNING id
        """,
        [workflow, now(), worktree, hash]
      )

    run
  end

  defp execution(db, run, name, count, hash, command) do
    [[id]] =
      query(
        db,
        """
        INSERT INTO executions(workflow_run_id,task,loop_count,started_at,definition_hash,command)
        VALUES(?,?,?,?,?,?) RETURNING id
        """,
        [run, name, count, now(), hash, JSON.encode!(command)]
      )

    id
  end

  def poll(root, uuid) do
    read(root, nil, fn db ->
      if table?(db, "submissions") do
        sql =
          "SELECT id, execution_status FROM submissions JOIN executions ON execution_id=id WHERE uuid=?"

        case query(db, sql, [uuid]) do
          [[_, "running"]] -> %{status: "NotYet"}
          [[id, _]] -> %{status: "Done", attempt_id: id}
          [] -> nil
        end
      end
    end)
  end

  # Only the lock owner may conclude that a previous server stopped mid-attempt.
  def recover(root) do
    if File.regular?(Path.join(root, @filename)) do
      exclusive(root, fn -> interrupt(root, nil, "Server interrupted") end)
    end
  end

  defp interrupt(root, uuid, reason) do
    database(root, fn db ->
      if table?(db, "submissions") do
        query(
          db,
          """
          UPDATE executions SET execution_status='interrupted', verdict='ERR', reason=?
          WHERE execution_status='running' AND id IN
            (SELECT execution_id FROM submissions WHERE ? IS NULL OR uuid=?)
          """,
          [reason, uuid, uuid]
        )
      end
    end)
  end

  defp uuid do
    <<a::48, _::4, b::12, _::2, c::62>> = :crypto.strong_rand_bytes(16)

    <<x::binary-8, y::binary-4, z::binary-4, w::binary-4, v::binary>> =
      Base.encode16(<<a::48, 4::4, b::12, 2::2, c::62>>, case: :lower)

    Enum.join([x, y, z, w, v], "-")
  end

  defp record(root, started, execute, start) do
    database(root, fn db ->
      :ok = DB.execute(db, @schema)
      id = start.(db)

      uuid =
        if started do
          uuid = uuid()
          query(db, "INSERT INTO submissions VALUES(?, ?)", [uuid, id])
          uuid
        end

      :ok = DB.execute(db, "COMMIT")

      if started, do: started.(uuid, id)

      result = if started, do: execute_submission(execute), else: execute.()
      :ok = DB.execute(db, "BEGIN IMMEDIATE")
      finish(db, id, result)
      :ok = DB.execute(db, "COMMIT")
      id
    end)
  end

  # A linked process can kill the worker without running its catch/after clauses.
  # Only repair its own unfinished row, never a later job in the same worktree.
  def watch_submission(root, uuid) when is_binary(uuid) do
    worker = self()

    spawn(fn ->
      ref = Process.monitor(worker)

      receive do
        {:DOWN, ^ref, :process, ^worker, :normal} -> :ok
        {:DOWN, ^ref, :process, ^worker, _} -> interrupt(root, uuid, "Worker interrupted")
      end
    end)
  end

  # The HTTP caller may be long gone. Preserve a terminal failure, never replay the work.
  defp execute_submission(execute) do
    execute.()
  catch
    kind, _ -> %{status: "interrupted", verdict: "ERR", reason: "Execution interrupted (#{kind})"}
  end

  defp finish(db, id, {status, code, reason, output, elapsed, changes}) do
    save_result(db, id, %{
      status: status,
      code: code,
      reason: reason,
      output: output,
      ms: elapsed,
      changes: changes,
      verdict: if(code == 0, do: "OK", else: "ERR")
    })
  end

  defp finish(db, id, result) do
    save_result(db, id, result)

    query(
      db,
      """
      UPDATE plan_attempts SET trace_hash=?,diff_hash=?,input_tokens=?,output_tokens=?,cost=?,
      currency=?,tool_calls=?,approval_wait_ms=? WHERE execution_id=?
      """,
      [
        store(db, result[:trace]),
        store(db, result[:diff]),
        result[:input_tokens],
        result[:output_tokens],
        result[:cost],
        result[:currency],
        result[:tool_calls],
        result[:approval_wait_ms],
        id
      ]
    )
  end

  defp save_result(db, id, result) do
    query(
      db,
      """
      UPDATE executions SET execution_status=?, exit_code=?, reason=?, output_hash=?,
      elapsed_ms=?, files_changed=?, verdict=? WHERE id=?
      """,
      [
        result.status,
        result[:code],
        result[:reason],
        store(db, result[:output]),
        result[:ms],
        result[:changes],
        result.verdict,
        id
      ]
    )
  end

  @summary """
  SELECT e.id,r.id,r.workflow,r.started_at,e.task,e.loop_count,e.started_at,e.execution_status,e.verdict,e.elapsed_ms
  """
  @keys ~w(id run workflow start task count time status verdict ms)a
  @from " FROM executions e JOIN workflow_runs r ON r.id=e.workflow_run_id "

  def progress(root, run) do
    read(root, [], fn db ->
      if table?(db, "plan_attempts") do
        sql =
          @summary <>
            ",r.worktree,e.reason,e.exit_code,output.data,diff.data" <>
            @from <>
            """
            JOIN plan_attempts a ON a.execution_id=e.id
            LEFT JOIN content output ON output.hash=e.output_hash
            LEFT JOIN content diff ON diff.hash=a.diff_hash
            WHERE a.plan_run_id=? ORDER BY e.id
            """

        keys = @keys ++ ~w(worktree reason code output diff)a

        for row <- query(db, sql, [run]) do
          attempt = Map.new(Enum.zip(keys, row))
          %{attempt | task: attempt.workflow <> "." <> attempt.task}
        end
      else
        []
      end
    end)
  end

  # Summarize recorded attempts, not plan readiness or developer acceptance.
  def plan_activity(root) do
    read(root, %{}, fn db ->
      if table?(db, "plan_attempts") do
        sql = """
        WITH activity AS (
          SELECT p.spec, p.plan_id, COUNT(DISTINCT p.id) AS runs, COUNT(*) AS attempts,
                 MAX(a.execution_id) AS latest
          FROM plan_runs p JOIN plan_attempts a ON a.plan_run_id=p.id
          WHERE p.project=? GROUP BY p.spec, p.plan_id
        )
        SELECT s.spec, s.plan_id, s.runs, s.attempts, a.plan_run_id, e.id,
               r.workflow, e.task, e.execution_status, e.verdict
        FROM activity s JOIN executions e ON e.id=s.latest
        JOIN plan_attempts a ON a.execution_id=e.id
        JOIN workflow_runs r ON r.id=e.workflow_run_id
        """

        for [spec, id, runs, attempts | latest] <- query(db, sql, [Path.expand(root)]),
            into: %{} do
          info = Map.new(Enum.zip(~w(run id workflow task status verdict)a, latest))
          {{spec, id}, Map.merge(info, %{runs: runs, attempts: attempts})}
        end
      else
        %{}
      end
    end)
  end

  def list(root) do
    read(root, [], fn db ->
      for row <- query(db, @summary <> @from <> "ORDER BY e.id DESC", []),
          do: Map.new(Enum.zip(@keys, row))
    end)
  end

  def get(root, id) when is_binary(id) do
    if Regex.match?(~r/\A[1-9][0-9]{0,18}\z/, id), do: get(root, String.to_integer(id))
  end

  def get(root, id) when is_integer(id) and id in 1..9_223_372_036_854_775_807 do
    read(root, nil, fn db ->
      sql =
        @summary <>
          ",r.worktree,e.command,e.reason,e.exit_code,e.files_changed,e.output_hash,r.definition_hash,e.definition_hash" <>
          @from <> "WHERE e.id=?"

      if row = List.first(query(db, sql, [id])) do
        keys =
          @keys ++ ~w(worktree command reason code changes output_hash workflow_hash task_hash)a

        info = Map.new(Enum.zip(keys, row))

        info
        |> Map.update!(:command, &JSON.decode!/1)
        |> Map.put(:output, fetch(db, info.output_hash))
        |> Map.put(:workflow_definition, fetch(db, info.workflow_hash))
        |> Map.put(:task_definition, fetch(db, info.task_hash))
        |> Map.merge(evidence(db, id))
      end
    end)
  end

  def get(_, _), do: nil

  # Reads need no migration or write lock, even on a command-only database.
  defp read(root, empty, fun) do
    if File.regular?(Path.join(root, @filename)) do
      database(
        root,
        @filename,
        5000,
        fn db ->
          :ok = DB.execute(db, "BEGIN")
          if table?(db, "executions"), do: fun.(db), else: empty
        end,
        mode: :readonly
      )
    else
      empty
    end
  end

  defp table?(db, name),
    do: query(db, "SELECT 1 FROM sqlite_master WHERE type='table' AND name=?", [name]) != []

  defp plan(db, run) do
    [[project, spec, id, start, revision, files, workflows, tasks]] =
      query(
        db,
        "SELECT project,spec,plan_id,started_at,revision_hash,files,workflows,tasks FROM plan_runs WHERE id=?",
        [run]
      )

    %{
      run: run,
      project: project,
      spec: spec,
      id: id,
      start: start,
      revision_hash: revision,
      file_hashes: JSON.decode!(files),
      workflows: JSON.decode!(workflows),
      tasks: JSON.decode!(tasks)
    }
  end

  defp evidence(db, id) do
    keys =
      ~w(plan trigger prompt_hashes manifest_hash assembled_hash feedback_hash trace_hash diff_hash input_tokens output_tokens cost currency tool_calls approval_wait_ms)a

    rows =
      if table?(db, "plan_attempts"),
        do:
          query(
            db,
            """
            SELECT plan_run_id,trigger_execution_id,prompt_hashes,manifest_hash,assembled_hash,feedback_hash,
            trace_hash,diff_hash,input_tokens,output_tokens,cost,currency,tool_calls,approval_wait_ms
            FROM plan_attempts WHERE execution_id=?
            """,
            [id]
          ),
        else: []

    data = Map.new(Enum.zip(keys, List.first(rows, List.duplicate(nil, length(keys)))))

    plan =
      if data.plan do
        plan = plan(db, data.plan)

        Map.merge(plan, %{
          revision: fetch(db, plan.revision_hash),
          files: snapshots(db, plan.file_hashes),
          workflow_definitions: snapshots(db, plan.workflows),
          task_definitions: snapshots(db, plan.tasks)
        })
      end

    hashes = data.prompt_hashes && JSON.decode!(data.prompt_hashes)

    Map.merge(data, %{
      plan: plan,
      prompt_hashes: hashes,
      prompts: hashes && Enum.map(hashes, &fetch(db, &1)),
      manifest: fetch(db, data.manifest_hash),
      assembled: fetch(db, data.assembled_hash),
      feedback: fetch(db, data.feedback_hash),
      trace: fetch(db, data.trace_hash),
      diff: fetch(db, data.diff_hash)
    })
  end

  defp snapshots(db, hashes), do: Map.new(hashes, fn {name, hash} -> {name, fetch(db, hash)} end)

  defp now, do: DateTime.utc_now() |> DateTime.to_iso8601()

  defp database(root, filename \\ @filename, timeout \\ 5000, fun, options \\ []) do
    path = Path.join(root, filename)
    if match?({:ok, _}, File.read_link(path)), do: raise(ArgumentError, "Invalid history path")
    new = not File.exists?(path)
    {:ok, db} = DB.open(path, options)

    try do
      if new, do: File.chmod!(path, 0o600)
      :ok = DB.set_busy_timeout(db, timeout)
      fun.(db)
    after
      DB.close(db)
    end
  end
end
