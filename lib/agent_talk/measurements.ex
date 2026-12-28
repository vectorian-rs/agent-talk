defmodule AgentTalk.Measurements do
  require Logger

  def snapshot(root) do
    paths =
      if File.exists?(Path.join(root, ".git")) do
        {files, 0} =
          System.cmd("git", ~w(ls-files -z --cached --others --exclude-standard), cd: root)

        String.split(files, <<0>>, trim: true)
      else
        files(root, "")
      end

    for path <- paths,
        not String.starts_with?(path, ".agent-talk.sqlite3"),
        {:ok, _} <- [Path.safe_relative(Path.dirname(path), root)],
        file = Path.join(root, path),
        {:ok, stat} <- [File.lstat(file)],
        stat.type in [:regular, :symlink],
        into: %{} do
      bytes = if stat.type == :symlink, do: File.read_link!(file), else: File.read!(file)
      {path, {stat.mode, :crypto.hash(:sha256, bytes)}}
    end
  rescue
    error in [File.Error, ErlangError, MatchError] ->
      Logger.warning("File changes unavailable: #{Exception.message(error)}")
      nil
  end

  defp files(root, dir, skip \\ []) do
    Enum.flat_map(File.ls!(Path.join(root, dir)) -- skip, fn name ->
      path = Path.join(dir, name)

      if File.lstat!(Path.join(root, path)).type == :directory,
        do: files(root, path),
        else: [path]
    end)
  end

  # Agent scope includes ignored files. Never follow links or skip a failed read.
  # The committed store is idle during execution. Include ordinary database
  # names and linked-worktree .git files; skip only the Git object directory.
  def working_files!(root) do
    skip =
      if match?({:ok, %{type: :directory}}, File.lstat(Path.join(root, ".git"))),
        do: [".git"],
        else: []

    for path <- files(root, "", skip), into: %{} do
      file = Path.join(root, path)
      stat = File.lstat!(file)

      bytes =
        case stat.type do
          :symlink -> File.read_link!(file)
          :regular -> File.read!(file)
          _ -> raise ArgumentError, "Unsupported file: #{path}"
        end

      unless String.valid?(path), do: raise(ArgumentError, "Invalid filename")
      {path, {stat.mode, bytes}}
    end
  end

  def report(before, current, scope) do
    paths = Enum.sort(Enum.uniq(Map.keys(before) ++ Map.keys(current)))
    changed = Enum.filter(paths, &(before[&1] != current[&1]))

    violations =
      Enum.reject(changed, fn path ->
        Enum.any?(scope, fn allowed ->
          if String.ends_with?(allowed, "/"),
            do: String.starts_with?(path, allowed),
            else: path == allowed
        end)
      end)

    diff = Enum.map_join(changed, "", &diff(&1, before[&1], current[&1]))
    {changes(before, current), diff, violations}
  end

  defp diff(path, old, new) do
    header = fn
      nil -> "/dev/null"
      {mode, _} -> "#{JSON.encode!(path)} #{Integer.to_string(mode, 8)}"
    end

    rows = List.myers_difference(lines(old), lines(new))

    body =
      for {kind, group} <- rows, line <- group, into: "" do
        prefix = %{eq: " ", ins: "+", del: "-"}[kind]

        ending =
          if String.ends_with?(line, "\n"), do: "", else: "\n\\ No newline at end of file\n"

        prefix <> line <> ending
      end

    "--- #{header.(old)}\n+++ #{header.(new)}\n" <> body
  end

  defp lines(nil), do: []
  defp lines({_, bytes}), do: Regex.split(~r/(?<=\n)/, bytes, trim: true)

  def changes(nil, _), do: nil
  def changes(_, nil), do: nil

  def changes(before, current) do
    paths = Enum.sort(Enum.uniq(Map.keys(before) ++ Map.keys(current)))

    changes =
      for path <- paths, before[path] != current[path] do
        type =
          cond do
            is_nil(before[path]) -> "created"
            is_nil(current[path]) -> "deleted"
            true -> "modified"
          end

        "#{type} #{path}"
      end

    Enum.join(changes, "\n")
  end
end
