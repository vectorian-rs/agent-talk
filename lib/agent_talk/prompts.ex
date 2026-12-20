defmodule AgentTalk.Prompts do
  @moduledoc "Build a catalog once. Requests select logical names, never file paths."
  @optional ~w(roles stacks tooling verification team)
  @categories ~w(plan build deploy)
  @folders @categories ++ ["base", "stages" | @optional]
  @activity_prefixes Enum.map(@categories, &(&1 <> "/"))
  @prefixes Enum.map(@optional, &(&1 <> "/"))
  @slug ~r/\A[a-z][a-z0-9-]*\z/

  @renderer "markdown-v1"
  # Only these two catalogs produced manifests before we recorded both identities.
  @legacy ~w(4155704749c99e5ca6fd30eddf887435025f0cc28f85ea1557e0e731813d3543
             ad2aebb85ee4b12c91ea22bf7ea79b2abfba4dad55b902b8481e8d24278291e4)

  def activity?(key), do: is_binary(key) and String.starts_with?(key, @activity_prefixes)

  @tla_methods ~w(verification/tla verification/create-tla verification/verify-tla)

  # Retained stage-based catalogs predate activity constraints. Replay them unchanged.
  def compatible_methods?("stages/" <> _, _), do: true

  def compatible_methods?(activity, parts) do
    case Enum.filter(parts, &(&1 in @tla_methods)) do
      [] -> true
      ["verification/tla"] -> true
      ["verification/create-tla"] -> activity == "build/create-formal-verification"
      ["verification/verify-tla"] -> activity == "build/verify"
      _ -> false
    end
  end

  def hash(bytes), do: :crypto.hash(:sha256, bytes) |> Base.encode16(case: :lower)

  def config_name(digest) do
    unless is_binary(digest) and Regex.match?(~r/\A[a-f0-9]{64}\z/, digest),
      do: raise(ArgumentError, "invalid config digest")

    binary_part(digest, 0, 12) <> "-config.json"
  end

  def load(root, digest \\ Application.fetch_env!(:agent_talk, :catalog_digest)) do
    validate!(root, config_bytes!(root, digest))
  end

  def config_bytes!(root, digest) do
    bytes = read_file!(root, config_name(digest))
    unless hash(bytes) == digest, do: raise(ArgumentError, "changed config")
    bytes
  end

  def decode_unique!(bytes) do
    unique = fn entries, acc ->
      object = Map.new(entries)
      if map_size(object) != length(entries), do: raise(ArgumentError, "duplicate key in JSON")
      {object, acc}
    end

    case JSON.decode(bytes, nil, object_finish: unique) do
      {value, nil, ""} -> value
      _ -> raise ArgumentError, "invalid JSON"
    end
  end

  def decode_config!(bytes) do
    case decode_unique!(bytes) do
      %{"files" => files, "profiles" => profiles} = config
      when is_map(files) and is_map(profiles) ->
        config

      _ ->
        raise ArgumentError, "invalid config"
    end
  end

  defp catalog!(root, bytes) do
    digest = hash(bytes)
    %{"files" => pins, "profiles" => profiles} = decode_config!(bytes)
    files = Enum.reduce(pins, %{}, fn {path, digest}, acc -> add(root, path, digest, acc) end)
    by_path = Map.new(files, fn {key, file} -> {file.path, key} end)

    %{
      files: files,
      by_path: by_path,
      profiles: profiles,
      config: config_name(digest),
      config_digest: digest
    }
  end

  def validate!(root, bytes) do
    catalog = catalog!(root, bytes)

    if catalog.config_digest not in @legacy and
         Enum.any?(Map.keys(catalog.files), &String.starts_with?(&1, "stages/")),
       do: raise(ArgumentError, "use a plan, build or deploy activity")

    Enum.each(catalog.profiles, fn {id, profile} ->
      stacks = Map.get(profile, "stack_tools", %{})
      selections = [[] | Enum.map(Map.keys(stacks), &["stacks/" <> &1])]

      unless Regex.match?(@slug, id) and
               Enum.all?(selections, &match?({:ok, _}, compose(catalog, ["@" <> id | &1]))) do
        raise ArgumentError, "invalid prompt profile: #{id}"
      end
    end)

    catalog
  end

  defp read_file!(root, path) do
    file = Path.join(root, path)
    unless File.lstat!(file).type == :regular, do: raise(ArgumentError, "invalid file: #{path}")
    File.read!(file)
  end

  defp add(root, path, digest, files) do
    [folder, filename] = String.split(path, "/")
    [_prefix, slug] = String.split(Path.basename(filename, ".md"), "-", parts: 2)
    key = folder <> "/" <> slug

    unless folder in @folders and Regex.match?(@slug, slug) and
             filename == String.slice(digest, 0, 12) <> "-" <> slug <> ".md" and
             not Map.has_key?(files, key),
           do: raise(ArgumentError, "invalid catalog path: #{path}")

    unless File.lstat!(Path.join(root, folder)).type == :directory,
      do: raise(ArgumentError, "invalid folder: #{folder}")

    body = read_file!(root, path)

    unless hash(body) == digest and String.valid?(body) and String.trim(body) != "",
      do: raise(ArgumentError, "invalid prompt: #{path}")

    Map.put(files, key, %{body: body, path: path})
  end

  def manifest(pack) do
    fields = ~w(stage profile config config_digest renderer allowed_tools components digest)a
    Map.new(Map.take(pack, fields), fn {key, value} -> {Atom.to_string(key), value} end)
  end

  @doc "Rebuild a stored composition and return its verified, ordered component bytes."
  def replay!(root, %{"config" => name, "components" => paths} = recorded) when is_list(paths) do
    legacy =
      not Map.has_key?(recorded, "renderer") and not Map.has_key?(recorded, "config_digest")

    recorded =
      if legacy do
        digest = Enum.find(@legacy, &(config_name(&1) == name))
        Map.merge(recorded, %{"config_digest" => digest, "renderer" => "markdown-v1"})
      else
        recorded
      end

    digest = recorded["config_digest"]

    unless config_name(digest) == name and recorded["renderer"] == @renderer,
      do: raise(ArgumentError, "unknown composition identity")

    catalog = catalog!(root, config_bytes!(root, digest))
    keys = Enum.map(paths, &catalog.by_path[&1])

    with true <- Enum.all?(keys, &is_binary/1),
         {base, [activity | extras]} <- Enum.split_while(keys, &base?/1),
         selector = String.replace_prefix(activity, "stages/", ""),
         {:ok, pack} <- recompose(catalog, recorded["profile"], selector, base, extras, legacy),
         true <- recorded == manifest(pack) do
      %{prompt: pack.prompt, files: Enum.map(keys, &catalog.files[&1])}
    else
      _ -> raise ArgumentError, "composition does not match manifest"
    end
  end

  def replay!(_, _), do: raise(ArgumentError, "missing composition manifest")

  defp recompose(catalog, nil, stage, base, extras, _),
    do: compose(catalog, [stage | base ++ extras])

  defp recompose(catalog, id, _, base, extras, legacy) do
    case catalog.profiles[id] do
      %{"parts" => [_ | fixed]} = profile ->
        # Old profiles had no base field. Only use bases explicitly recorded in this attempt.
        catalog =
          if legacy and not Map.has_key?(profile, "base"),
            do: put_in(catalog.profiles[id]["base"], base),
            else: catalog

        additions = Enum.filter(extras, &(selector?(&1) and &1 not in fixed))
        compose(catalog, ["@" <> id | additions])

      _ ->
        :error
    end
  end

  def with_input(pack, input) do
    text = if String.ends_with?(input, "\n"), do: input, else: input <> "\n"
    pack.prompt <> "\n# Task\n\n" <> text
  end

  def compose(catalog, ["@" <> id | extra]) do
    with %{"parts" => [stage | parts], "allowed_tools" => allowed, "guidance" => guidance} =
           profile <- catalog.profiles[id],
         base when is_list(base) <- profile["base"],
         true <- Enum.all?(base, &base?/1),
         true <- is_list(allowed) and is_list(guidance),
         true <- Enum.all?(extra, &selector?/1),
         true <- Enum.all?(parts, &selector?/1),
         additions =
           for(
             "stacks/" <> stack <- extra,
             tool <- get_in(profile, ["stack_tools", stack]) || [],
             do: tool
           ),
         tools = allowed ++ additions,
         true <-
           Enum.uniq(tools) == tools and
             Enum.all?(tools, &(is_binary(&1) and Regex.match?(@slug, &1))),
         true <- Enum.all?(guidance, &(&1 in tools)),
         selected = [stage | parts ++ extra ++ Enum.map(guidance, &("tooling/" <> &1))],
         {:ok, pack} <- compose_parts(catalog, selected, base) do
      names = if tools == [], do: "none", else: Enum.join(tools, ", ")

      policy =
        "\n# External tool policy\n\nAllowed tools: #{names}. Use only these external tools. Respect stricter project rules. Stop if a required tool is unavailable.\n"

      prompt = pack.prompt <> policy

      {:ok,
       Map.merge(pack, %{profile: id, allowed_tools: tools, prompt: prompt, digest: hash(prompt)})}
    else
      _ -> :error
    end
  end

  def compose(catalog, [stage | extras]) when is_list(extras) do
    {base, parts} = Enum.split_with(extras, &base?/1)
    compose_parts(catalog, [stage | parts], base)
  end

  def compose(_, _), do: :error
  defp base?(key), do: is_binary(key) and String.starts_with?(key, "base/")
  defp selector?(key), do: optional?(key) and not String.starts_with?(key, "tooling/")

  defp compose_parts(catalog, [stage | extras], base) when is_binary(stage) and is_list(extras) do
    # Retained catalogs used unqualified names in stages/.
    {category, activity} =
      if activity?(stage) do
        {hd(String.split(stage, "/")), stage}
      else
        {stage, "stages/" <> stage}
      end

    keys = base ++ [activity] ++ extras

    if Enum.all?(extras, &optional?/1) and Enum.uniq(keys) == keys and
         compatible_methods?(activity, extras) and
         Enum.all?(keys, &Map.has_key?(catalog.files, &1)) do
      files = Enum.map(keys, &Map.fetch!(catalog.files, &1))
      prompt = Enum.map_join(files, "\n", & &1.body)

      {:ok,
       %{
         config: catalog.config,
         config_digest: catalog.config_digest,
         renderer: @renderer,
         stage: category,
         prompt: prompt,
         digest: hash(prompt),
         parts: keys,
         components: Enum.map(files, & &1.path)
       }}
    else
      :error
    end
  end

  defp compose_parts(_, _, _), do: :error
  defp optional?(key) when is_binary(key), do: String.starts_with?(key, @prefixes)
  defp optional?(_), do: false
end
