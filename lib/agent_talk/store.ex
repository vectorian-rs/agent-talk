defmodule AgentTalk.Store do
  use GenServer
  alias AgentTalk.Results
  alias Exqlite.Sqlite3, as: DB

  def start_link(path), do: GenServer.start_link(__MODULE__, path, name: __MODULE__)

  def submit(key, fingerprint, resolve),
    do: GenServer.call(__MODULE__, {:submit, key, fingerprint, resolve})

  def plan(project), do: GenServer.call(__MODULE__, {:plan, project})
  def activate(project, review), do: GenServer.call(__MODULE__, {:activate, project, review})
  def cancel(id), do: GenServer.call(__MODULE__, {:cancel, id})
  def running(id), do: GenServer.cast(__MODULE__, {:running, id})

  def planned_attempt(project, id),
    do: GenServer.call(__MODULE__, {:planned_attempt, project, id})

  def idle?, do: GenServer.call(__MODULE__, :idle)
  def details(id), do: GenServer.call(__MODULE__, {:details, id})

  def assess(id, outcome, refs \\ nil),
    do: GenServer.call(__MODULE__, {:assess, id, outcome, refs})

  def available?(bindings), do: GenServer.call(__MODULE__, {:available, bindings})
  def evidence(id, bytes), do: GenServer.call(__MODULE__, {:evidence, id, bytes})

  def project_list(ids), do: GenServer.call(__MODULE__, {:project_list, ids})

  def review(action), do: GenServer.call(__MODULE__, {:review, action})

  def project_history(project, activity, page),
    do: GenServer.call(__MODULE__, {:project_history, project, activity, page})

  def snapshot, do: GenServer.call(__MODULE__, :snapshot)

  def runs(project, state, page),
    do: GenServer.call(__MODULE__, {:runs, project, state, page})

  @impl true
  def init(path) when is_binary(path), do: init({path, nil})

  def init({path, port}) when not is_map(port), do: init({path, %{otlp_port: port}})

  def init({path, config}) do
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
      CREATE TABLE IF NOT EXISTS artifacts (
        id TEXT, kind TEXT, expires INTEGER, pin TEXT, size INTEGER, purged INTEGER DEFAULT 0,
        PRIMARY KEY(id,kind)
      );
      CREATE INDEX IF NOT EXISTS due ON artifacts(expires) WHERE purged=0;
      CREATE TEMP VIEW history AS
        SELECT attempts.rowid AS seq, attempts.*,
               coalesce(state,case when exit_code is null then 'interrupted' else 'finished' end) AS state
        FROM attempts LEFT JOIN requests USING(id);
      -- Map folder/HASH-slug.md to folder/slug before filtering and paging.
      -- The activity can follow base components; stage alone is only a group.
      CREATE TEMP VIEW prompt_history AS
        SELECT history.*, manifest, metrics,
          (SELECT substr(value,1,instr(value,'/')) ||
                  substr(value,instr(value,'-')+1,length(value)-instr(value,'-')-3)
           FROM json_each(manifest,'$.components')
           WHERE substr(value,1,instr(value,'/')-1) IN ('plan','build','deploy','stages')
             AND value GLOB '*/????????????-*.md'
           LIMIT 1) AS activity
        FROM history LEFT JOIN details USING(id);
      UPDATE requests SET state='interrupted' WHERE state IN ('accepted','running');
      """)

    state = %{
      db: db,
      active: nil,
      config: config,
      otlp_port: config.otlp_port,
      purge_cursor: 0
    }

    {:ok, purge(state)}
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
             {:ok, job} <- resolve.(fn project -> status(db, project) end),
             true <- available?(s, job[:execution][:bindings] || []) do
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

  def handle_call({:project_list, ids}, _, s) do
    rows =
      for id <- ids do
        active = query(s.db, "SELECT 1 FROM plans WHERE project=? LIMIT 1", [id]) != []
        {id, active}
      end

    {:reply, rows, s}
  end

  # Serialize code exchange, revocation and review operations with the records they protect.
  def handle_call({:review, op}, from, s) do
    case op do
      {:list, page} ->
        rows =
          query(
            s.db,
            "SELECT id,project,task,agent,state,outcome,datetime(started_ms/1000,'unixepoch') FROM history ORDER BY seq DESC LIMIT 101 OFFSET ?",
            [(page - 1) * 100]
          )

        {:reply, Enum.split(rows, 100), s}

      {:details, id} ->
        {:reply, review_details(s, id), s}

      {:evidence, _, _} ->
        handle_call(op, from, s)

      {:decide, id, outcome, kind} ->
        refs =
          if kind != "",
            do: for(k <- [kind, "evidence"], do: get_in(artifacts(s, id, k), [k, :reference]))

        handle_call({:assess, id, outcome, refs}, from, s)
    end
  end

  def handle_call(:idle, _, s),
    do: {:reply, is_nil(s.active) and AgentTalk.Runner.Group.available?(), s}

  # Only immutable planned identities qualify. Never load retained artifacts for controls.
  def handle_call({:planned_attempt, project, id}, _, s) do
    sql = """
    SELECT task,revision,state,started_ms,elapsed_ms,exit_code,outcome,summary
    FROM history JOIN planned USING(id) LEFT JOIN diagnostics USING(id)
    WHERE project=? AND id=?
    """

    attempt =
      case query(s.db, sql, [project, id]) do
        [[task, revision, state, start, elapsed, code, outcome, summary]] ->
          %{
            id: id,
            project: project,
            task: task,
            revision: revision,
            state: state,
            started_ms: start,
            elapsed_ms: elapsed,
            exit: code,
            outcome: outcome,
            hints: if(summary, do: JSON.decode!(summary)["categories"] || [], else: [])
          }

        [] ->
          nil
      end

    {:reply, attempt, s}
  end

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
          artifacts = artifacts(s, id, :api)

          %{
            trace_id: id,
            state: state,
            execution: metadata && JSON.decode!(metadata),
            output_digest: output,
            evidence: reference,
            artifacts: artifacts,
            output: get_in(artifacts, ["output", :status]) || "not_retained",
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

  def handle_call({:available, bindings}, _, s), do: {:reply, available?(s, bindings), s}

  def handle_call({:evidence, id, bytes}, _, s) do
    sql =
      "SELECT project,agent,expires FROM artifacts JOIN history USING(id) WHERE id=? AND kind='evidence' AND pin IS NULL AND purged=0 AND state='finished' AND outcome IS NULL"

    result =
      with [[project, agent, expires]] <- query(s.db, sql, [id]),
           profile = get_in(s.config, [:projects, project, :profiles, agent]),
           true <- "evidence" in (profile["retain"] || []),
           [pin | _] = row <-
             Results.save(s.config, id, project, profile, expires, "evidence", bytes),
           :ok <- record_artifact(s, row) do
        {:ok, %{reference: "local:evidence:" <> pin}}
      else
        _ -> :error
      end

    {:reply, result, s}
  end

  def handle_call({:assess, id, outcome, refs}, _from, %{db: db} = s) do
    if outcome == "verified" and is_nil(refs) and dependency?(db, id) do
      {:reply, :references_required, s}
    else
      changed = (is_nil(refs) or valid_refs?(s, id, refs)) and assess_once(db, id, outcome, refs)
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

  def handle_call({:project_history, project, activity, page}, _, s) do
    sql = """
    SELECT id,datetime(started_ms/1000,'unixepoch'),activity,stage,digest,
           json_extract(metrics,'$.model'),elapsed_ms,json_extract(metrics,'$.cost'),state,exit_code,outcome
    FROM prompt_history WHERE project=? AND (?2 IS NULL OR activity=?2)
    ORDER BY seq DESC LIMIT 101 OFFSET ?
    """

    rows = query(s.db, sql, [project, activity, (page - 1) * 100])
    {:reply, Enum.split(rows, 100), s}
  end

  # Only public composition metadata and reviewable fields, never task bodies or stdin.
  defp review_details(s, id) do
    sql = """
    SELECT project,task,agent,state,exit_code,elapsed_ms,outcome,json_extract(metadata,'$.commit'),summary,
           datetime(started_ms/1000,'unixepoch'),activity,stage,digest,manifest,metrics,
           json_extract(metadata,'$.permissions'),json_extract(metadata,'$.pi'),
           json_extract(metadata,'$.revision'),output,reference
    FROM prompt_history LEFT JOIN executions USING(id) LEFT JOIN diagnostics USING(id)
    LEFT JOIN evidence USING(id) WHERE id=?
    """

    case query(s.db, sql, [id]) do
      [
        [
          project,
          task,
          profile,
          state,
          code,
          elapsed,
          outcome,
          commit,
          summary,
          started,
          activity,
          stage,
          digest,
          manifest,
          metrics,
          permissions,
          pi,
          revision,
          output,
          evidence
        ]
      ] ->
        %{
          id: id,
          project: project,
          task: task,
          profile: profile,
          commit: commit,
          revision: revision,
          started: started,
          activity: activity,
          stage: stage,
          digest: digest,
          manifest: manifest && JSON.decode!(manifest),
          metrics: metrics && JSON.decode!(metrics),
          permissions: permissions && JSON.decode!(permissions),
          pi: pi && JSON.decode!(pi),
          result_source: reference_source(output),
          evidence_source: reference_source(evidence),
          state: state,
          exit: code,
          elapsed_ms: elapsed,
          outcome: outcome,
          artifacts: artifacts(s, id, :review),
          diagnostics: summary && JSON.decode!(summary)
        }

      [] ->
        nil
    end
  end

  defp reference_source(nil), do: nil
  defp reference_source("local:changes:" <> _), do: "File changes"
  defp reference_source("local:output:" <> _), do: "Output"
  defp reference_source("local:evidence:" <> _), do: "Independent checks"
  defp reference_source(_), do: "External (see CLI)"

  defp available?(s, bindings) do
    Enum.all?(bindings, &valid_refs?(s, &1.attempt, [&1.output, &1.evidence]))
  end

  defp valid_refs?(s, id, refs) do
    Results.valid_refs?(refs, fn kind -> artifacts(s, id, kind)[kind] end)
  end

  defp artifacts(s, id, scope) do
    kind = if is_binary(scope), do: scope

    sql =
      "SELECT project,agent,kind,expires,pin,size FROM artifacts JOIN attempts USING(id) WHERE id=? AND (?2 IS NULL OR kind=?2)"

    for [_, _, kind, expires, _, _] = row <- query(s.db, sql, [id, kind]),
        scope != :review or kind in ~w(output changes evidence),
        into: %{} do
      {kind, Map.put(Results.fetch(s.config, id, row), :expires, expires)}
    end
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
        "SELECT task,id,state,outcome,output,reference,exit_code FROM planned JOIN history USING(id) LEFT JOIN evidence USING(id) WHERE revision=? ORDER BY seq"

      attempts =
        query(db, sql, [revision])
        |> Enum.group_by(&hd/1, fn [_, id, state, outcome, output, reference, exit] ->
          %{
            "id" => id,
            "state" => state,
            "exit" => exit,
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

  defp capacity?(db, count) do
    [[used]] = query(db, "SELECT count(*) FROM artifacts WHERE purged=0", [])
    used + count <= 1024
  end

  defp admit(%{db: db} = s, key, fingerprint, job) do
    id = new_id()
    manifest = job.manifest
    kinds = job.command["retain"] || []
    # Reserve one 64 KiB slot per approved kind, including evidence uploaded later.
    space = kinds == [] or capacity?(db, length(kinds))
    expires = System.system_time(:second) + (job.command["retention_days"] || 0) * 86_400

    transaction(db, fn ->
      sql = "INSERT INTO attempts VALUES (?,?,?,?,?,?,?,NULL,NULL,NULL)"

      query(
        db,
        sql,
        [id | job.labels] ++
          [manifest["stage"], manifest["digest"], System.system_time(:millisecond)]
      )

      for kind <- kinds do
        query(db, "INSERT INTO artifacts(id,kind,expires,purged) VALUES (?,?,?,?)", [
          id,
          kind,
          expires,
          if(space, do: 0, else: 1)
        ])
      end

      pending = if job.command["pi"], do: JSON.encode!(%{complete: false})
      query(db, "INSERT INTO details VALUES (?,?,?)", [id, JSON.encode!(manifest), pending])

      if job[:revision] do
        query(db, "INSERT INTO planned VALUES (?,?)", [id, job.revision])
      end

      if job[:execution],
        do: query(db, "INSERT INTO executions VALUES (?,?)", [id, JSON.encode!(job.execution)])

      query(db, "INSERT INTO requests VALUES (?,?,?,'accepted')", [id, key, fingerprint])
    end)

    job =
      if kinds == [] or not space do
        job
      else
        config = Map.take(s.config, [:private_dir, :token_hash])
        Map.put(job, :capture, &Results.capture(config, id, expires, &1, &2))
      end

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
  def handle_info(:purge, s), do: {:noreply, purge(s)}

  def handle_info({ref, result}, %{active: {id, %Task{ref: ref}}} = s) do
    Process.demonitor(ref, [:flush])
    finish(s, id, result)
  end

  def handle_info({:DOWN, ref, _, _, _}, %{active: {id, %Task{ref: ref}}} = s),
    do: finish(s, id, {"interrupted", nil})

  defp purge(s) do
    # Rotate through due rows so failed deletions cannot starve the next batch.
    sql = """
    SELECT rowid,id,kind FROM artifacts WHERE purged=0 AND expires<=?
    ORDER BY rowid<=?, rowid LIMIT 100
    """

    rows = query(s.db, sql, [System.system_time(:second), s.purge_cursor])

    for [_, id, kind] <- rows,
        not match?({^id, _}, s.active),
        Results.delete(s.config, id, kind) do
      query(s.db, "UPDATE artifacts SET purged=1 WHERE id=? AND kind=?", [id, kind])
    end

    Process.send_after(self(), :purge, 60_000)
    %{s | purge_cursor: hd(List.last(rows, [0]))}
  end

  defp finish(s, id, {state, code}), do: finish(s, id, {state, code, nil, nil, nil})

  defp finish(%{db: db} = s, id, {state, code, metrics, diagnostics, artifacts}) do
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

    for row when is_list(row) <- artifacts || [], do: record_artifact(s, row)

    if diagnostics,
      do: save_summary(db, "INSERT INTO diagnostics (summary, id) VALUES (?,?)", id, diagnostics)

    metrics =
      if metrics, do: save_summary(db, "UPDATE details SET metrics=? WHERE id=?", id, metrics)

    AgentTalk.OTLP.export(s.otlp_port, id, {:attempt, timing, now, state, code, metrics})
    {:noreply, %{s | active: nil}}
  end

  defp record_artifact(s, [_, _, id, kind] = row) do
    [[1]] =
      query(s.db, "UPDATE artifacts SET pin=?,size=? WHERE id=? AND kind=? RETURNING 1", row)

    :ok
  rescue
    _ ->
      # Never leave unpublished bytes blocking an explicit evidence upload.
      Results.delete(s.config, id, kind)
      :error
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
