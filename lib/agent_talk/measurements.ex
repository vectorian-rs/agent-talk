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

  defp files(root, dir) do
    Enum.flat_map(File.ls!(Path.join(root, dir)), fn name ->
      path = Path.join(dir, name)

      if File.lstat!(Path.join(root, path)).type == :directory,
        do: files(root, path),
        else: [path]
    end)
  end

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
