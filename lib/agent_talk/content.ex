defmodule AgentTalk.Content do
  alias Exqlite.Sqlite3, as: DB

  # Definitions have no source bytes after resolution. Sort object keys recursively,
  # but retain array order (steps, prompts, arguments).
  def definition(value), do: JSON.encode!(value, &encode/2)

  defp encode(map, encoder) when is_map(map) do
    map
    |> Enum.sort_by(fn {key, _} -> to_string(key) end)
    |> :json.encode_key_value_list_checked(encoder)
  end

  defp encode(value, encoder), do: JSON.protocol_encode(value, encoder)

  def store(_, nil), do: nil

  def store(db, data) do
    hash = :crypto.hash(:sha256, data) |> Base.encode16(case: :lower)

    query(db, "INSERT INTO content VALUES (?, ?, ?) ON CONFLICT(hash) DO NOTHING", [
      hash,
      {:blob, data},
      byte_size(data)
    ])

    hash
  end

  def fetch(_, nil), do: nil

  def fetch(db, hash) do
    [[data]] = query(db, "SELECT data FROM content WHERE hash=?", [hash])
    data
  end

  def query(db, sql, args) do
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
