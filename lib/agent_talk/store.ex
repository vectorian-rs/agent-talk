defmodule AgentTalk.Store do
  use GenServer
  alias Exqlite.Sqlite3, as: DB

  def start_link(path), do: GenServer.start_link(__MODULE__, path, name: __MODULE__)

  def record(labels, stage, digest, manifest \\ %{}),
    do: GenServer.call(__MODULE__, {:record, labels, stage, digest, manifest})

  def finish(id, code, metrics \\ nil),
    do: GenServer.call(__MODULE__, {:finish, id, code, metrics})

  def details(id), do: GenServer.call(__MODULE__, {:details, id})
  def assess(id, outcome), do: GenServer.call(__MODULE__, {:assess, id, outcome})
  def snapshot, do: GenServer.call(__MODULE__, :snapshot)

  @impl true
  def init(path) do
    {:ok, db} = DB.open(path)

    :ok =
      DB.execute(db, """
      CREATE TABLE IF NOT EXISTS attempts (
        id TEXT PRIMARY KEY, project TEXT, agent TEXT, task TEXT, stage TEXT,
        digest TEXT, started_ms INTEGER, elapsed_ms INTEGER, exit_code INTEGER, outcome TEXT
      );
      CREATE TABLE IF NOT EXISTS details (id TEXT PRIMARY KEY, manifest TEXT, metrics TEXT)
      """)

    {:ok, db}
  end

  @impl true
  def handle_call({:record, labels, stage, digest, manifest}, _from, db) do
    id = Base.encode16(:crypto.strong_rand_bytes(16), case: :lower)
    sql = "INSERT INTO attempts VALUES (?,?,?,?,?,?,?,NULL,NULL,NULL)"
    :ok = DB.execute(db, "BEGIN")
    [] = query(db, sql, [id | labels] ++ [stage, digest, System.system_time(:millisecond)])
    [] = query(db, "INSERT INTO details VALUES (?,?,NULL)", [id, JSON.encode!(manifest)])
    :ok = DB.execute(db, "COMMIT")
    {:reply, id, db}
  end

  def handle_call({:details, id}, _from, db) do
    rows =
      query(
        db,
        "SELECT manifest,metrics,exit_code,elapsed_ms,outcome FROM details JOIN attempts USING(id) WHERE id=?",
        [id]
      )

    details =
      case rows do
        [[manifest, metrics, code, elapsed_ms, outcome]] ->
          %{
            manifest: JSON.decode!(manifest),
            model_input: "unknown",
            pi: metrics && JSON.decode!(metrics),
            exit: code,
            elapsed_ms: elapsed_ms,
            outcome: outcome
          }

        [] ->
          nil
      end

    {:reply, details, db}
  end

  def handle_call({:finish, id, code, metrics}, _from, db) do
    sql =
      "UPDATE attempts SET elapsed_ms=max(0, ?-started_ms), exit_code=? WHERE id=? AND exit_code IS NULL"

    :ok = DB.execute(db, "BEGIN")
    {:reply, changed, _} = update(db, sql, [System.system_time(:millisecond), code, id])

    if changed and not is_nil(metrics),
      do: query(db, "UPDATE details SET metrics=? WHERE id=?", [JSON.encode!(metrics), id])

    :ok = DB.execute(db, "COMMIT")
    {:reply, changed, db}
  end

  def handle_call({:assess, id, outcome}, _from, db) do
    sql = "UPDATE attempts SET outcome=? WHERE id=? AND exit_code IS NOT NULL AND outcome IS NULL"
    update(db, sql, [outcome, id])
  end

  def handle_call(:snapshot, _from, db) do
    groups =
      query(
        db,
        """
        SELECT project, agent, stage, digest, count(*), count(exit_code),
               sum(CASE WHEN exit_code=0 THEN 1 ELSE 0 END), round(avg(elapsed_ms)),
               count(outcome), sum(CASE WHEN outcome='verified' THEN 1 ELSE 0 END)
        FROM attempts GROUP BY project, agent, stage, digest ORDER BY max(rowid) DESC
        """,
        []
      )

    recent =
      query(
        db,
        """
        SELECT project, agent, stage, digest, datetime(started_ms/1000,'unixepoch'), elapsed_ms, exit_code, outcome
        FROM attempts ORDER BY rowid DESC LIMIT 100
        """,
        []
      )

    {:reply, {groups, recent}, db}
  end

  defp update(db, sql, args) do
    [] = query(db, sql, args)
    {:ok, count} = DB.changes(db)
    {:reply, count == 1, db}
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
