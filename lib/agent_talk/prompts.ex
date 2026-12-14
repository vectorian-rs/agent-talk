defmodule AgentTalk.Prompts do
  @moduledoc "Build a catalog once. Requests select logical names, never file paths."
  @optional ~w(roles stacks tooling verification team)
  @folders ["base", "stages" | @optional]
  @prefixes Enum.map(@optional, &(&1 <> "/"))
  @slug ~r/\A[a-z][a-z0-9-]*\z/

  def hash(bytes), do: :crypto.hash(:sha256, bytes) |> Base.encode16(case: :lower)

  def load(root, name \\ Application.fetch_env!(:agent_talk, :catalog)) do
    unless Regex.match?(~r/\A[a-f0-9]{12}-config\.json\z/, name),
      do: raise(ArgumentError, "invalid config name")

    bytes = File.read!(Path.join(root, name))

    unless name == String.slice(hash(bytes), 0, 12) <> "-config.json",
      do: raise(ArgumentError, "changed config")

    %{"files" => pins, "profiles" => profiles} = JSON.decode!(bytes)
    files = Enum.reduce(pins, %{}, fn {path, digest}, acc -> add(root, path, digest, acc) end)
    catalog = %{files: files, profiles: profiles, config: name}

    Enum.each(profiles, fn {id, profile} ->
      stacks = Map.get(profile, "stack_tools", %{})
      selections = [[] | Enum.map(Map.keys(stacks), &["stacks/" <> &1])]

      unless Regex.match?(@slug, id) and
               Enum.all?(selections, &match?({:ok, _}, compose(catalog, ["@" <> id | &1]))) do
        raise ArgumentError, "invalid prompt profile: #{id}"
      end
    end)

    catalog
  end

  defp add(root, path, digest, files) do
    [folder, filename] = String.split(path, "/")
    [_prefix, slug] = String.split(Path.basename(filename, ".md"), "-", parts: 2)
    key = folder <> "/" <> slug

    unless folder in @folders and Regex.match?(@slug, slug) and
             filename == String.slice(digest, 0, 12) <> "-" <> slug <> ".md" and
             not Map.has_key?(files, key),
           do: raise(ArgumentError, "invalid catalog path: #{path}")

    body = File.read!(Path.join(root, path))

    unless hash(body) == digest and String.valid?(body) and String.trim(body) != "",
      do: raise(ArgumentError, "invalid prompt: #{path}")

    Map.put(files, key, %{body: body, path: path})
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
    keys = base ++ ["stages/" <> stage] ++ extras

    if Enum.all?(extras, &optional?/1) and Enum.uniq(keys) == keys and
         Enum.all?(keys, &Map.has_key?(catalog.files, &1)) do
      files = Enum.map(keys, &Map.fetch!(catalog.files, &1))
      prompt = Enum.map_join(files, "\n", & &1.body)

      {:ok,
       %{
         config: catalog.config,
         stage: stage,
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
