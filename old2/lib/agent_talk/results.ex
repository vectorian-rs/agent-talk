defmodule AgentTalk.Results do
  @moduledoc "Bounded, owner-approved text artifacts. SQLite holds references, not private bytes."
  alias AgentTalk.{Config, TaskDefinition}

  @limit 65_536
  @kinds ~w(task stdin output changes evidence)

  def valid_policy?(profile) do
    kinds = Map.get(profile, "retain", [])
    paths = Map.get(profile, "change_paths", [])

    is_list(kinds) and kinds -- @kinds == [] and
      (kinds == [] or profile["retention_days"] in 1..365) and
      (not Map.has_key?(profile, "report") or (profile["report"] == "v1" and "output" in kinds)) and
      is_list(paths) and length(paths) <= 16 and Enum.uniq(paths) == paths and
      if("changes" in kinds, do: is_map(profile["task"]) and paths != [], else: paths == []) and
      Enum.all?(
        paths,
        &(is_binary(&1) and byte_size(&1) <= 256 and
            Regex.match?(~r/\A[\w-][\w.-]*(?:\/[\w-][\w.-]*)*\z/, &1))
      )
  end

  # Only inspect named paths in the fresh snapshot, before launch and after group exit.
  def files(_, nil), do: nil

  def files(dir, paths) do
    true = AgentTalk.OS.realpath(dir) == dir
    Map.new(paths, fn name -> {name, file(dir, Path.split(name))} end)
  rescue
    _ -> nil
  end

  defp file(dir, [name | rest]) do
    path = Path.join(dir, name)

    case File.lstat(path) do
      {:error, :enoent} ->
        nil

      {:ok, %{type: :directory}} when rest != [] ->
        file(path, rest)

      {:ok, %{type: :regular, links: 1, mode: mode}} when rest == [] ->
        %{text: read!(path), executable: Bitwise.band(mode, 0o111) != 0}

      _ ->
        raise "unsupported snapshot entry"
    end
  end

  defp read!(path) do
    bytes = File.open!(path, [:read, :binary], &IO.binread(&1, @limit + 1))
    if bytes == :eof, do: "", else: text!(bytes)
  end

  defp text!(bytes) do
    true =
      byte_size(bytes) <= @limit and String.valid?(bytes) and not String.contains?(bytes, <<0>>)

    bytes
  end

  defp content("task", job, _), do: job.task
  defp content("stdin", job, _), do: job.input

  defp content("output", job, output) do
    if job.command["report"], do: TaskDefinition.report!(text!(output))
    output
  end

  defp content("changes", job, _) do
    paths = job.command["change_paths"]
    current = files(job.directory, paths)

    changes =
      for name <- paths,
          Map.fetch!(job.before, name) != Map.fetch!(current, name),
          do: %{path: name, file: current[name]}

    JSON.encode!(changes)
  end

  def capture(config, id, expires, job, output) do
    for kind <- job.command["retain"] -- ["evidence"] do
      try do
        bytes = content(kind, job, output)
        save(config, id, hd(job.labels), job.command, expires, kind, bytes)
      rescue
        _ -> nil
      end
    end
  end

  def valid_refs?([output, evidence], lookup) do
    valid?(output, ~w(changes output), lookup) and valid?(evidence, ["evidence"], lookup)
  end

  defp valid?("local:" <> ref = full, kinds, lookup) do
    [kind | _] = String.split(ref, ":", parts: 2)
    kind in kinds and match?(%{reference: ^full}, lookup.(kind))
  end

  defp valid?(digest, _, _), do: is_binary(digest) and Regex.match?(~r/\A[a-f0-9]{64}\z/, digest)

  def save(config, id, project, profile, expires, kind, bytes) do
    true = expires > System.system_time(:second)
    path = path!(config, id, kind)
    text!(bytes)
    pin = pin(config, id, project, profile, kind, bytes)

    write!(File.open!(path, [:write, :binary, :exclusive]), path, bytes)
    [pin, byte_size(bytes), id, kind]
  rescue
    _ -> nil
  end

  # Only clean up a file we created, never an existing result.
  defp write!(file, path, bytes) do
    try do
      File.chmod!(path, 0o600)
      :ok = IO.binwrite(file, bytes)
    after
      :ok = File.close(file)
    end
  rescue
    error ->
      File.rm(path)
      reraise error, __STACKTRACE__
  end

  defp pin(config, id, project, profile, kind, bytes) do
    scope =
      case kind do
        "changes" -> profile["change_paths"]
        "output" -> profile["report"]
        _ -> nil
      end

    Config.pin(config, project, {id, kind, scope, bytes})
  end

  def fetch(config, id, [project, agent, kind, expires, pin, size]) do
    profile = get_in(config, [:projects, project, :profiles, agent])

    cond do
      expires <= System.system_time(:second) ->
        %{status: "expired"}

      kind not in (profile["retain"] || []) ->
        %{status: "not_retained"}

      is_nil(pin) ->
        %{status: "incomplete"}

      true ->
        path = path!(config, id, kind)

        with {:ok, %{type: :regular, links: 1, size: ^size}} <- File.lstat(path),
             true <- Config.private?(path, AgentTalk.OS.effective_uid(), :regular),
             bytes = read!(path),
             ^pin <- pin(config, id, project, profile, kind, bytes) do
          %{status: "available", content: bytes, bytes: size, reference: "local:#{kind}:#{pin}"}
        else
          {:error, :enoent} -> %{status: "missing"}
          _ -> %{status: "incomplete"}
        end
    end
  rescue
    _ -> %{status: "incomplete"}
  end

  def delete(config, id, kind) do
    File.rm(path!(config, id, kind)) in [:ok, {:error, :enoent}]
  rescue
    _ -> false
  end

  defp path!(config, id, kind) do
    true = kind in @kinds and Regex.match?(~r/\A[0-9a-f]{32}\z/, id)
    dir = config.private_dir

    true =
      Config.private?(dir, AgentTalk.OS.effective_uid(), :directory) and
        Config.canonical_dir?(dir, :config)

    Path.join(dir, "result-#{id}-#{kind}")
  end
end
