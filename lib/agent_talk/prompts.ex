defmodule AgentTalk.Prompts do
  @moduledoc "Build a catalog once. Requests select logical names, never file paths."
  @base ["base/ponytail", "base/standard-english"]
  @optional ~w(roles stacks tooling verification team)
  @folders ["base", "stages" | @optional]
  @prefixes Enum.map(@optional, &(&1 <> "/"))
  @slug ~r/\A[a-z][a-z0-9-]*\z/

  def hash(bytes), do: :crypto.hash(:sha256, bytes) |> Base.encode16(case: :lower)

  def load(root) do
    files = Path.wildcard(Path.join(root, "*/*.md")) |> Enum.reduce(%{}, &add/2)
    Enum.each(@base, &Map.fetch!(files, &1))
    profiles = Path.join(root, "profiles.json") |> File.read!() |> JSON.decode!()
    true = is_map(profiles)

    Enum.each(profiles, fn {name, profile} ->
      unless Regex.match?(@slug, name) and match?({:ok, _}, compose_profile(files, profile)) do
        raise ArgumentError, "invalid prompt profile: #{name}"
      end
    end)

    %{files: files, profiles: profiles}
  end

  defp add(path, catalog) do
    folder = Path.basename(Path.dirname(path))
    [prefix, slug] = String.split(Path.basename(path, ".md"), "-", parts: 2)
    key = folder <> "/" <> slug
    body = File.read!(path)

    unless folder in @folders and Regex.match?(@slug, slug) and String.valid?(body) and
             String.trim(body) != "" and prefix == String.slice(hash(body), 0, 12) and
             not Map.has_key?(catalog, key) do
      raise ArgumentError, "invalid hash, name or duplicate prompt: #{path}"
    end

    Map.put(catalog, key, %{body: body, path: folder <> "/" <> Path.basename(path)})
  end

  def compose(catalog, ["@" <> name]) do
    compose_profile(catalog.files, Map.get(catalog.profiles, name))
  end

  def compose(catalog, selection), do: compose_parts(catalog.files, selection)

  defp compose_profile(files, %{"parts" => [stage | extras], "allowed_tools" => tools} = profile)
       when map_size(profile) == 2 and is_list(tools) do
    with true <- Enum.all?(tools, &is_binary/1),
         false <- Enum.any?(extras, &(is_binary(&1) and String.starts_with?(&1, "tooling/"))),
         selection = [stage | extras] ++ Enum.map(tools, &("tooling/" <> &1)),
         {:ok, pack} <- compose_parts(files, selection) do
      names =
        case tools do
          [] -> "none"
          _ -> Enum.join(tools, ", ")
        end

      prompt =
        pack.prompt <>
          "\n# External tool policy\n\nAllowed tools: #{names}. Use only these external tools. Respect stricter project rules. Stop if a required tool is unavailable.\n"

      {:ok, Map.merge(pack, %{allowed_tools: tools, prompt: prompt, digest: hash(prompt)})}
    else
      _ -> :error
    end
  end

  defp compose_profile(_, _), do: :error

  defp compose_parts(catalog, [stage | extras]) when is_binary(stage) and is_list(extras) do
    keys = @base ++ ["stages/" <> stage] ++ extras

    if Enum.all?(extras, &optional?/1) and Enum.uniq(keys) == keys and
         Enum.all?(keys, &Map.has_key?(catalog, &1)) do
      files = Enum.map(keys, &Map.fetch!(catalog, &1))
      prompt = Enum.map_join(files, "\n", & &1.body)

      {:ok,
       %{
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

  defp compose_parts(_, _), do: :error
  defp optional?(key) when is_binary(key), do: String.starts_with?(key, @prefixes)
  defp optional?(_), do: false
end
