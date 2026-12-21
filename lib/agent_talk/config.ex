defmodule AgentTalk.Config do
  @moduledoc "Local projects, reusable Pi profiles and registered commands."
  alias AgentTalk.{Plan, Prompts}

  def path,
    do:
      System.get_env(
        "AGENT_TALK_CONFIG",
        Path.join(System.user_home!(), ".config/agent-talk/config.toml")
      )

  def load!(catalog, file \\ path()) do
    with {:ok, %{"projects" => projects} = config} <- read(file) do
      shared = shared_profiles!(config)
      registry = entries!(projects, &project!(&1, catalog, shared))

      %{
        catalog: catalog,
        private_dir: Path.dirname(file),
        pin_key: pin_key!(Path.dirname(file), config["token"]),
        csrf_key: :crypto.strong_rand_bytes(32),
        projects: registry,
        otlp_port: config["otlp_port"]
      }
    else
      _ -> raise ArgumentError, "Expected a private Agent Talk TOML config with projects"
    end
  end

  def pin(config, project, value) do
    key = :crypto.mac(:hmac, :sha256, config.pin_key, "project:" <> project)

    :crypto.mac(:hmac, :sha256, key, :erlang.term_to_binary({1, value}, [:deterministic]))
    |> Base.encode16(case: :lower)
  end

  # Former credentials are only used to preserve existing fingerprints on upgrade.
  defp pin_key!(dir, token) do
    path = Path.join(dir, "pin.key")

    case read_private(path) do
      {:ok, <<key::binary-size(32)>>} ->
        key

      _ ->
        key = if token, do: :crypto.hash(:sha256, token), else: :crypto.strong_rand_bytes(32)
        File.write!(path, "", [:exclusive])
        File.chmod!(path, 0o600)
        File.write!(path, key)
        key
    end
  end

  @doc false
  def read_private(file) do
    with :absolute <- Path.type(file),
         owner = AgentTalk.OS.effective_uid(),
         directory = Path.dirname(file),
         true <- private?(directory, owner, :directory),
         true <- canonical_dir?(directory, :config),
         true <- private?(file, owner, :regular) do
      File.read(file)
    else
      _ -> :error
    end
  end

  defp read(file) do
    with {:ok, bytes} <- read_private(file),
         {:ok, %{"projects" => _} = config} <- TomlElixir.decode(bytes),
         true <- Map.keys(config) -- ~w(token projects agents profiles otlp_port) == [],
         true <- not Map.has_key?(config, "otlp_port") or config["otlp_port"] in 1..65535,
         true <- not Map.has_key?(config, "token") or valid_hex?(config["token"], 64) do
      {:ok, config}
    else
      _ -> :error
    end
  end

  def private?(path, owner, type) do
    case File.lstat(path) do
      {:ok, %{type: ^type, uid: ^owner, mode: mode}} -> Bitwise.band(mode, 0o077) == 0
      _ -> false
    end
  end

  @doc "Decode exactly one JSON request, rejecting duplicate fields at any depth."
  def decode_json(bytes) do
    {:ok, Prompts.decode_unique!(bytes)}
  rescue
    ArgumentError -> :error
  end

  defp entries!(entries, validate) when is_function(validate, 1),
    do: entries!(entries, fn _, value -> validate.(value) end)

  defp entries!(entries, validate) do
    unless is_map(entries) and map_size(entries) > 0,
      do: raise(ArgumentError, "Expected nonempty registry")

    Map.new(entries, fn {id, value} ->
      unless Plan.label?(id) and is_map(value),
        do: raise(ArgumentError, "Invalid project or profile")

      {id, validate.(id, value)}
    end)
  end

  defp shared_profiles!(%{"agents" => agents, "profiles" => profiles}) do
    agents =
      entries!(agents, fn agent ->
        unless Map.keys(agent) -- ~w(executable provider model version) == [],
          do: raise(ArgumentError, "Invalid Pi agent")

        pi =
          agent
          |> Map.delete("executable")
          |> Map.put_new("version", "unknown")
          |> Map.put("tools", [])

        profile!(%{
          "executable" => agent["executable"],
          "args" => [],
          "pi" => pi,
          "env" => ["HOME", "PATH"],
          "timeout_ms" => 600_000,
          "retain" => ["output"],
          "retention_days" => 30
        })
      end)

    entries!(profiles, fn name, profile ->
      agent = agents[profile["agent"]]
      overrides = Map.drop(profile, ~w(agent thinking target tools))

      unless agent &&
               Map.keys(overrides) -- ~w(env timeout_ms retain retention_days change_paths report) ==
                 [],
             do: raise(ArgumentError, "Invalid shared profile or unknown agent")

      pi = Map.merge(agent["pi"], Map.take(profile, ~w(thinking tools)))
      command = agent |> Map.merge(overrides) |> Map.put("pi", pi)

      case Map.fetch(profile, "target") do
        :error ->
          profile!(command)

        {:ok, target} ->
          policy = %{
            "target" => target,
            "model" => name,
            "harness" => "pi",
            "version" => pi["version"],
            "tools" => pi["tools"]
          }

          profile!(Map.put(command, "task", policy))
      end
    end)
  end

  defp shared_profiles!(config) do
    if Map.has_key?(config, "agents") or Map.has_key?(config, "profiles"),
      do: raise(ArgumentError, "Specify both agents and profiles")

    %{}
  end

  defp project!(project, catalog, shared) do
    directory = project["directory"]

    unless absolute?(directory) and Path.expand(directory) == directory and
             canonical_dir?(directory, :project),
           do: raise(ArgumentError, "Expected an existing canonical project directory")

    guidance = Map.drop(project, ~w(directory profiles plan approvals bindings local_browsing))

    guidance =
      case Map.pop(guidance, "stack") do
        {nil, fields} ->
          fields

        {stack, fields} ->
          if Map.has_key?(fields, "targets"),
            do: raise(ArgumentError, "Use stack or targets, not both")

          fields |> Map.put("targets", %{"app" => stack}) |> Map.put_new("tools", [])
      end

    Plan.validate_project!(catalog, guidance)

    %{
      directory: directory,
      guidance: guidance,
      approvals: optional!(project, "approvals", &approval!/1),
      bindings:
        optional!(project, "bindings", fn deps ->
          Map.new(deps, fn {name, id} ->
            unless Plan.label?(name), do: raise(ArgumentError, "Invalid binding")
            {name, hex!(id, 32)}
          end)
        end),
      plan: review!(project["plan"]),
      profiles:
        if(is_nil(project["profiles"]) and shared != %{},
          do: shared,
          else: entries!(project["profiles"], &profile!/1)
        )
    }
  end

  defp optional!(project, key, validate) do
    if Map.has_key?(project, key), do: entries!(project[key], validate), else: %{}
  end

  defp approval!(%{"id" => id, "pin" => pin} = record) when map_size(record) == 2 do
    unless Plan.label?(id), do: raise(ArgumentError, "Invalid approval")
    hex!(pin, 64)
    record
  end

  defp approval!(_), do: raise(ArgumentError, "Invalid approval")

  defp valid_hex?(v, size),
    do: is_binary(v) and byte_size(v) == size and Regex.match?(~r/\A[a-f0-9]+\z/, v)

  defp hex!(v, size) do
    unless valid_hex?(v, size),
      do: raise(ArgumentError, "Invalid reference")

    v
  end

  defp review!(nil), do: nil

  defp review!(%{"commit" => commit, "tasks" => ids, "spec" => spec} = plan)
       when map_size(plan) == 3 and is_binary(commit) and is_list(ids) do
    unless Regex.match?(~r/\A[a-f0-9]{40}(?:[a-f0-9]{24})?\z/, commit) and Plan.label?(spec) and
             length(ids) in 1..100 and Enum.all?(ids, &Plan.label?/1),
           do: raise(ArgumentError, "Invalid review")

    plan
  end

  defp review!(_), do: raise(ArgumentError, "Invalid review")

  def canonical_dir?(path, scope) do
    match?({:ok, %{type: :directory}}, File.lstat(path)) and
      (scope == :project or File.lstat(Path.join(path, ".git")) == {:error, :enoent}) and
      (path == "/" or canonical_dir?(Path.dirname(path), scope))
  end

  defp profile!(profile) do
    exe = profile["executable"]
    args = profile["args"]
    env = Map.get(profile, "env", [])
    retention = Map.get(profile, "retention_days", 0)

    unless Map.keys(profile) --
             ~w(executable args env timeout_ms retention_days task pi retain change_paths report) ==
             [] and
             AgentTalk.Results.valid_policy?(profile) and
             (not Map.has_key?(profile, "task") or policy?(profile["task"])) and pi?(profile) and
             absolute?(exe) and File.regular?(exe) and System.find_executable(exe) == exe and
             is_list(args) and Enum.all?(args, &string?/1) and
             is_list(env) and Enum.uniq(env) == env and Enum.all?(env, &env_name?/1) and
             profile["timeout_ms"] in 1..86_400_000 and retention in 0..365 do
      raise ArgumentError, "Invalid execution profile"
    end

    Map.merge(%{"env" => env, "retention_days" => retention}, profile)
  end

  defp pi?(%{"pi" => %{"tools" => tools} = pi, "args" => []} = profile)
       when is_list(tools) do
    task = profile["task"]

    Map.keys(pi) -- ~w(provider model version tools thinking) == [] and
      Map.get(pi, "thinking", "off") in ~w(off minimal low medium high xhigh max) and
      Enum.all?(~w(provider model version), &identifier?(pi[&1])) and
      Enum.uniq(tools) == tools and tools -- ~w(read edit write bash grep find ls) == [] and
      (is_nil(task) or
         (task["harness"] == "pi" and task["version"] == pi["version"] and task["tools"] == tools))
  end

  defp pi?(profile), do: not Map.has_key?(profile, "pi") and profile["task"]["harness"] != "pi"

  defp policy?(%{"tools" => tools} = p) when map_size(p) == 5 and is_list(tools) do
    Enum.all?(~w(target harness model), &Plan.label?(p[&1])) and identifier?(p["version"]) and
      Enum.uniq(tools) == tools and
      Enum.all?(tools, &Plan.label?/1)
  end

  defp policy?(_), do: false

  defp identifier?(v),
    do: is_binary(v) and Regex.match?(~r/\A[a-zA-Z0-9][a-zA-Z0-9._-]{0,119}\z/, v)

  defp absolute?(value), do: string?(value) and Path.type(value) == :absolute
  defp string?(value), do: is_binary(value) and not String.contains?(value, <<0>>)

  defp env_name?(name),
    do:
      is_binary(name) and
        Regex.match?(~r/\A(?!AGENT_TALK_|OTEL_|HONEYCOMB_)[A-Za-z_][A-Za-z0-9_]*\z/, name)
end
