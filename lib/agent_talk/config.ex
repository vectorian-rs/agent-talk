defmodule AgentTalk.Config do
  @moduledoc "Owner-only hub configuration. The CLI needs only the credential."
  alias AgentTalk.Plan

  def path,
    do:
      System.get_env(
        "AGENT_TALK_CONFIG",
        Path.join(System.user_home!(), ".config/agent-talk/config.json")
      )

  def credential do
    with {:ok, config} <- read(path()), do: {:ok, config["token"]}
  end

  def load!(catalog, file \\ path()) do
    with {:ok, %{"token" => token, "projects" => projects}} <- read(file) do
      registry = entries!(projects, &project!(&1, catalog))
      %{catalog: catalog, token_hash: :crypto.hash(:sha256, token), projects: registry}
    else
      _ -> raise ArgumentError, "Expected a private Agent Talk config with a token and projects"
    end
  end

  defp read(file) do
    with :absolute <- Path.type(file),
         {uid, 0} <- System.cmd("/usr/bin/id", ["-u"]),
         owner = String.to_integer(String.trim(uid)),
         directory = Path.dirname(file),
         true <- private?(directory, owner, :directory),
         true <- canonical_dir?(directory, :config),
         true <- private?(file, owner, :regular),
         {:ok, bytes} <- File.read(file),
         {:ok, %{"token" => token, "projects" => _} = config} when map_size(config) == 2 <-
           decode_json(bytes),
         true <- is_binary(token) and Regex.match?(~r/\A[0-9a-f]{64}\z/, token) do
      {:ok, config}
    else
      _ -> :error
    end
  end

  defp private?(path, owner, type) do
    case File.lstat(path) do
      {:ok, %{type: ^type, uid: ^owner, mode: mode}} -> Bitwise.band(mode, 0o077) == 0
      _ -> false
    end
  end

  @doc "Decode exactly one config or request, rejecting duplicate fields at any depth."
  def decode_json(bytes) do
    case JSON.decode(bytes, nil, object_finish: &unique_object/2) do
      {value, nil, ""} -> {:ok, value}
      _ -> :error
    end
  catch
    :duplicate_key -> :error
  end

  defp unique_object(pairs, acc) do
    object = Map.new(pairs)
    if map_size(object) != length(pairs), do: throw(:duplicate_key)
    {object, acc}
  end

  defp entries!(entries, validate) do
    unless is_map(entries) and map_size(entries) > 0,
      do: raise(ArgumentError, "Expected nonempty registry")

    Map.new(entries, fn {id, value} ->
      unless Regex.match?(~r/\A[a-zA-Z0-9_-]{1,40}\z/, id) and is_map(value),
        do: raise(ArgumentError, "Invalid project or profile")

      {id, validate.(value)}
    end)
  end

  defp project!(project, catalog) do
    directory = project["directory"]

    unless absolute?(directory) and Path.expand(directory) == directory and
             canonical_dir?(directory, :project),
           do: raise(ArgumentError, "Expected an existing canonical project directory")

    guidance = Map.drop(project, ~w(directory profiles))
    Plan.validate_project!(catalog, guidance)

    %{
      directory: directory,
      guidance: guidance,
      profiles: entries!(project["profiles"], &profile!/1)
    }
  end

  defp canonical_dir?(path, scope) do
    match?({:ok, %{type: :directory}}, File.lstat(path)) and
      (scope == :project or File.lstat(Path.join(path, ".git")) == {:error, :enoent}) and
      (path == "/" or canonical_dir?(Path.dirname(path), scope))
  end

  defp profile!(profile) do
    exe = profile["executable"]
    args = profile["args"]
    env = Map.get(profile, "env", [])
    retention = Map.get(profile, "retention_days", 0)

    unless Map.keys(profile) -- ~w(executable args env timeout_ms retention_days) == [] and
             absolute?(exe) and File.regular?(exe) and System.find_executable(exe) == exe and
             is_list(args) and Enum.all?(args, &string?/1) and
             is_list(env) and Enum.uniq(env) == env and Enum.all?(env, &env_name?/1) and
             profile["timeout_ms"] in 1..86_400_000 and retention in 0..365 do
      raise ArgumentError, "Invalid execution profile"
    end

    Map.merge(%{"env" => env, "retention_days" => retention}, profile)
  end

  defp absolute?(value), do: string?(value) and Path.type(value) == :absolute
  defp string?(value), do: is_binary(value) and not String.contains?(value, <<0>>)

  defp env_name?(name),
    do: is_binary(name) and Regex.match?(~r/\A(?!AGENT_TALK_)[A-Za-z_][A-Za-z0-9_]*\z/, name)
end
