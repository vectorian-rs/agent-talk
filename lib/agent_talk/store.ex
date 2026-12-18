defmodule AgentTalk.Store do
  use GenServer
  alias Exqlite.Sqlite3, as: DB

  def start_link(path), do: GenServer.start_link(__MODULE__, path, name: __MODULE__)

  def submit(key, fingerprint, resolve),
    do: GenServer.call(__MODULE__, {:submit, key, fingerprint, resolve})

  def plan(project), do: GenServer.call(__MODULE__, {:plan, project})
  def activate(project, review), do: GenServer.call(__MODULE__, {:activate, project, review})
  def cancel(id), do: GenServer.call(__MODULE__, {:cancel, id})
  def running(id), do: GenServer.cast(__MODULE__, {:running, id})
  def details(id), do: GenServer.call(__MODULE__, {:details, id})

  def assess(id, outcome, refs \\ nil),
    do: GenServer.call(__MODULE__, {:assess, id, outcome, refs})

  def snapshot, do: GenServer.call(__MODULE__, :snapshot)

  def runs(project, state, page),
    do: GenServer.call(__MODULE__, {:runs, project, state, page})

  @impl true
  def init(path) when is_binary(path), do: init({path, nil})

  def init({path, port}) do
    {:ok, db} = DB.open(path)

    :ok =
      DB.execute(db, """
      CREATE TABLE IF NOT EXISTS attempts (
        id TEXT PRIMARY KEY, project TEXT, agent TEXT, task TEXT, stage TEXT,
        digest TEXT, started_ms INTEGER, elapsed_ms INTEGER, exit_code INTEGER, outcome TEXT
      );
      CREATE TABLE IF NOT EXISTS details (id TEXT PRIMARY KEY, manifest TEXT, metrics TEXT);
      CREATE TABLE IF NOT EXISTS diagnostics (id TEXT PRIMARY KEY, summary TEXT NOT NULL);
      CREATE TABLE IF NOT EXISTS requests (
        id TEXT PRIMARY KEY, request_id TEXT UNIQUE, fingerprint TEXT, state TEXT NOT NULL
      );
      CREATE TABLE IF NOT EXISTS plans (revision TEXT PRIMARY KEY,project TEXT,definition TEXT);
      CREATE TABLE IF NOT EXISTS planned (id TEXT PRIMARY KEY,revision TEXT);
      CREATE TABLE IF NOT EXISTS evidence (id TEXT PRIMARY KEY,output TEXT,reference TEXT);
      CREATE TABLE IF NOT EXISTS executions (id TEXT PRIMARY KEY,metadata TEXT);
      CREATE TEMP VIEW history AS
        SELECT attempts.rowid AS seq, attempts.*,
               coalesce(state,case when exit_code is null then 'interrupted' else 'finished' end) AS state
        FROM attempts LEFT JOIN requests USING(id);
      UPDATE requests SET state='interrupted' WHERE state IN ('accepted','running');
      """)

    {:ok, %{db: db, active: nil, otlp_port: port}}
  end

  @impl true
  def handle_call({:plan, project}, _, s), do: {:reply, status(s.db, project), s}

  def handle_call({:activate, project, review}, _, %{active: nil, db: db} = s) do
    unless match?({_, ^review}, latest(db, project)) do
      query(db, "INSERT INTO plans VALUES (?,?,?)", [new_id(), project, JSON.encode!(review)])
    end

    {:reply, {:ok, %{plan: status(db, project)}}, s}
  end

  def handle_call({:activate, _, _}, _, s), do: {:reply, :conflict, s}

  def handle_call({:submit, key, fingerprint, resolve}, _, %{db: db} = s) do
    case query(db, "SELECT id,fingerprint FROM requests WHERE request_id=?", [key]) do
      [[id, ^fingerprint]] ->
        {:reply, {:accepted, id}, s}

      [] when is_nil(s.active) ->
        with true <- AgentTalk.Runner.Group.available?(),
             {:ok, job} <- resolve.(fn project -> status(db, project) end) do
          admit(s, key, fingerprint, job)
        else
          false -> {:reply, :conflict, s}
          _ -> {:reply, :error, s}
        end

      _ ->
        {:reply, :conflict, s}
    end
  end

  def handle_call({:cancel, id}, _, %{active: {id, worker}} = s) do
    send(worker.pid, :cancel)
    {:reply, true, s}
  end

  def handle_call({:cancel, _}, _, s), do: {:reply, false, s}

  def handle_call({:details, id}, _from, %{db: db} = s) do
    rows =
      query(
        db,
        "SELECT manifest,metrics,exit_code,elapsed_ms,outcome,state,metadata,output,reference,summary FROM details JOIN history USING(id) LEFT JOIN executions USING(id) LEFT JOIN evidence USING(id) LEFT JOIN diagnostics USING(id) WHERE id=?",
        [id]
      )

    details =
      case rows do
        [
          [
            manifest,
            metrics,
            code,
            elapsed_ms,
            outcome,
            state,
            metadata,
            output,
            reference,
            diagnostics
          ]
        ] ->
          %{
            trace_id: id,
            state: state,
            execution: metadata && JSON.decode!(metadata),
            output_digest: output,
            evidence: reference,
            output: "not_retained",
            manifest: JSON.decode!(manifest),
            model_input: "unknown",
            pi: metrics && JSON.decode!(metrics),
            diagnostics: diagnostics && JSON.decode!(diagnostics),
            exit: code,
            elapsed_ms: elapsed_ms,
            outcome: outcome
          }

        [] ->
          nil
      end

    {:reply, details, s}
  end

  def handle_call({:assess, id, outcome, refs}, _from, %{db: db} = s) do
    if outcome == "verified" and is_nil(refs) and dependency?(db, id) do
      {:reply, :references_required, s}
    else
      changed = assess_once(db, id, outcome, refs)
      if changed, do: AgentTalk.OTLP.export(s.otlp_port, id, {:assessment, outcome})
      {:reply, changed, s}
    end
  end

  def handle_call(:snapshot, _from, %{db: db} = s) do
    groups =
      query(
        db,
        """
        SELECT project, agent, stage, digest, count(*), count(*) FILTER (WHERE state='finished'),
               count(*) FILTER (WHERE state='finished' AND exit_code=0),
               round(avg(elapsed_ms) FILTER (WHERE state='finished')),
               count(outcome), count(*) FILTER (WHERE outcome='verified')
        FROM history GROUP BY project, agent, stage, digest ORDER BY max(seq) DESC
        """,
        []
      )

    {:reply, {groups, recent(db, "", "", 5, 0)}, s}
  end

  def handle_call({:runs, project, state, page}, _from, %{db: db} = s) do
    rows = recent(db, project, state, 101, (page - 1) * 100)
    {runs, rest} = Enum.split(rows, 100)
    {:reply, {runs, rest != []}, s}
  end

  defp dependency?(db, id) do
    sql =
      "SELECT task,definition FROM planned JOIN plans USING(revision) JOIN history USING(id) WHERE id=? AND state='finished' AND outcome IS NULL"

    case query(db, sql, [id]) do
      [[task, definition]] ->
        Enum.any?(JSON.decode!(definition)["tasks"], &(task in &1["depends_on"]))

      [] ->
        false
    end
  end

  defp assess_once(db, id, outcome, refs) do
    sql =
      "UPDATE attempts SET outcome=? WHERE id=? AND outcome IS NULL AND id IN (SELECT id FROM history WHERE state='finished')"

    transaction(db, fn ->
      [] = query(db, sql, [outcome, id])
      {:ok, count} = DB.changes(db)
      if count == 1 and refs, do: query(db, "INSERT INTO evidence VALUES (?,?,?)", [id | refs])
      count == 1
    end)
  end

  defp recent(db, project, state, limit, offset) do
    query(
      db,
      """
      SELECT project, agent, stage, digest, datetime(started_ms/1000,'unixepoch'), state, elapsed_ms, exit_code, outcome
      FROM history WHERE (?1='' OR project=?1) AND (?2='' OR state=?2)
      ORDER BY seq DESC LIMIT ?3 OFFSET ?4
      """,
      [project, state, limit, offset]
    )
  end

  defp latest(db, project) do
    sql = "SELECT revision,definition FROM plans WHERE project=? ORDER BY rowid DESC LIMIT 1"

    case query(db, sql, [project]) do
      [[revision, definition]] -> {revision, JSON.decode!(definition)}
      [] -> nil
    end
  end

  defp status(db, project) do
    with {revision, plan} <- latest(db, project) do
      sql =
        "SELECT task,id,state,outcome,output,reference FROM planned JOIN history USING(id) LEFT JOIN evidence USING(id) WHERE revision=? ORDER BY seq"

      attempts =
        query(db, sql, [revision])
        |> Enum.group_by(&hd/1, fn [_, id, state, outcome, output, reference] ->
          %{
            "id" => id,
            "state" => state,
            "outcome" => outcome,
            "output" => output,
            "evidence" => reference
          }
        end)

      tasks =
        for task <- plan["tasks"],
            do: Map.put(task, "attempts", Map.get(attempts, task["id"], []))

      Map.merge(plan, %{"revision" => revision, "tasks" => tasks})
    end
  end

  defp new_id, do: Base.encode16(:crypto.strong_rand_bytes(16), case: :lower)

  defp admit(%{db: db} = s, key, fingerprint, job) do
    id = new_id()
    manifest = job.manifest

    transaction(db, fn ->
      sql = "INSERT INTO attempts VALUES (?,?,?,?,?,?,?,NULL,NULL,NULL)"

      query(
        db,
        sql,
        [id | job.labels] ++
          [manifest["stage"], manifest["digest"], System.system_time(:millisecond)]
      )

      pending = if job.command["pi"], do: JSON.encode!(%{complete: false})
      query(db, "INSERT INTO details VALUES (?,?,?)", [id, JSON.encode!(manifest), pending])

      if job[:revision] do
        query(db, "INSERT INTO planned VALUES (?,?)", [id, job.revision])
      end

      if job[:execution],
        do: query(db, "INSERT INTO executions VALUES (?,?)", [id, JSON.encode!(job.execution)])

      query(db, "INSERT INTO requests VALUES (?,?,?,'accepted')", [id, key, fingerprint])
    end)

    owner = self()

    worker =
      Task.Supervisor.async_nolink(AgentTalk.Workers, fn ->
        AgentTalk.Runner.run(owner, id, job)
      end)

    {:reply, {:accepted, id}, %{s | active: {id, worker}}}
  end

  @impl true
  def handle_cast({:running, id}, %{db: db} = s) do
    query(db, "UPDATE requests SET state='running' WHERE id=? AND state='accepted'", [id])
    {:noreply, s}
  end

  @impl true
  def handle_info({ref, result}, %{active: {id, %Task{ref: ref}}} = s) do
    Process.demonitor(ref, [:flush])
    finish(s, id, result)
  end

  def handle_info({:DOWN, ref, _, _, _}, %{active: {id, %Task{ref: ref}}} = s),
    do: finish(s, id, {"interrupted", nil})

  defp finish(s, id, {state, code}), do: finish(s, id, {state, code, nil, nil})

  defp finish(%{db: db} = s, id, {state, code, metrics, diagnostics}) do
    now = System.system_time(:nanosecond)

    [timing] =
      transaction(db, fn ->
        query(db, "UPDATE requests SET state=? WHERE id=?", [state, id])

        query(
          db,
          "UPDATE attempts SET elapsed_ms=max(0,?-started_ms),exit_code=? WHERE id=? RETURNING started_ms,elapsed_ms,stage,digest",
          [div(now, 1_000_000), code, id]
        )
      end)

    if diagnostics,
      do: save_summary(db, "INSERT INTO diagnostics (summary, id) VALUES (?,?)", id, diagnostics)

    metrics =
      if metrics, do: save_summary(db, "UPDATE details SET metrics=? WHERE id=?", id, metrics)

    AgentTalk.OTLP.export(s.otlp_port, id, {:attempt, timing, now, state, code, metrics})
    {:noreply, %{s | active: nil}}
  end

  # Terminal state is already committed. Leave the incomplete marker on failure.
  defp save_summary(db, sql, id, metrics) do
    query(db, sql, [JSON.encode!(metrics), id])
    metrics
  rescue
    _ ->
      require Logger
      Logger.warning("Attempt metrics unavailable")
      %{"complete" => false}
  end

  defp transaction(db, fun) do
    :ok = DB.execute(db, "BEGIN IMMEDIATE")
    value = fun.()
    :ok = DB.execute(db, "COMMIT")
    value
  end

  defp query(db, sql, args) do
    {:ok, stmt} = DB.prepare(db, sql)

    try do
      :ok = DB.bind(stmt, args)
      {:ok, rows} = DB.fetch_all(db, stmt)
      rows
    after
      DB.release(db, stmt)
    end
  end
end
