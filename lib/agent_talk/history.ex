defmodule AgentTalk.History do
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

  def record!(root, workflow, name, definition, task, execute) do
    database(root, fn db ->
      :ok = DB.execute(db, @schema)

      [[run]] =
        query(
          db,
          """
          INSERT INTO workflow_runs(workflow, started_at, worktree, definition_hash)
          VALUES (?, ?, ?, ?) RETURNING id
          """,
          [workflow, now(), root, store(db, JSON.encode!(definition))]
        )

      [[id]] =
        query(
          db,
          """
          INSERT INTO executions(workflow_run_id, task, started_at, definition_hash, command)
          VALUES (?, ?, ?, ?, ?) RETURNING id
          """,
          [run, name, now(), store(db, JSON.encode!(task)), JSON.encode!(task["command"])]
        )

      :ok = DB.execute(db, "COMMIT")

      {status, code, reason, output, elapsed, changes} = execute.()
      verdict = if code == 0, do: "OK", else: "ERR"
      :ok = DB.execute(db, "BEGIN IMMEDIATE")

      query(
        db,
        """
        UPDATE executions SET execution_status=?, exit_code=?, reason=?, output_hash=?,
          elapsed_ms=?, files_changed=?, verdict=? WHERE id=?
        """,
        [status, code, reason, store(db, output), elapsed, changes, verdict, id]
      )

      :ok = DB.execute(db, "COMMIT")
      id
    end)
  end

  def get(root, id) do
    if File.regular?(Path.join(root, @filename)) do
      database(root, fn db ->
        sql = """
        SELECT r.workflow, r.started_at, e.task, e.loop_count, e.started_at, e.command,
               e.verdict, e.reason, e.exit_code, e.elapsed_ms, e.files_changed, c.data
        FROM executions e JOIN workflow_runs r ON r.id=e.workflow_run_id
        LEFT JOIN content c ON c.hash=e.output_hash WHERE e.id=?
        """

        if row = List.first(query(db, sql, [id])) do
          keys = ~w(workflow start task count time command verdict reason code ms changes output)a
          Map.new(Enum.zip(keys, row)) |> Map.update!(:command, &JSON.decode!/1)
        end
      end)
    end
  end

  defp now, do: DateTime.utc_now() |> DateTime.to_iso8601()

  defp store(db, data) do
    hash = :crypto.hash(:sha256, data) |> Base.encode16(case: :lower)

    query(db, "INSERT INTO content VALUES (?, ?, ?) ON CONFLICT(hash) DO NOTHING", [
      hash,
      {:blob, data},
      byte_size(data)
    ])

    hash
  end

  defp database(root, filename \\ @filename, timeout \\ 5000, fun) do
    path = Path.join(root, filename)
    if match?({:ok, _}, File.read_link(path)), do: raise(ArgumentError, "Invalid history path")
    new = not File.exists?(path)
    {:ok, db} = DB.open(path)

    try do
      if new, do: File.chmod!(path, 0o600)
      :ok = DB.set_busy_timeout(db, timeout)
      fun.(db)
    after
      DB.close(db)
    end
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
