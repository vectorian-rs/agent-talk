defmodule AgentTalk.Prompts do
  @moduledoc "Build a catalog once. Requests select logical names, never file paths."
  @base ["base/ponytail", "base/standard-english"]
  @optional ~w(roles stacks tooling verification team)
  @folders ["base", "stages" | @optional]
  @prefixes Enum.map(@optional, &(&1 <> "/"))
  @slug ~r/\A[a-z][a-z0-9-]*\z/

  def hash(bytes), do: :crypto.hash(:sha256, bytes) |> Base.encode16(case: :lower)

  def load(root) do
    catalog = Path.wildcard(Path.join(root, "*/*.md")) |> Enum.reduce(%{}, &add/2)
    Enum.each(@base, &Map.fetch!(catalog, &1))
    catalog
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

    Map.put(catalog, key, body)
  end

  def compose(catalog, [stage | extras]) when is_binary(stage) do
    keys = @base ++ ["stages/" <> stage] ++ extras

    if Enum.all?(extras, &optional?/1) and Enum.uniq(keys) == keys and
         Enum.all?(keys, &Map.has_key?(catalog, &1)) do
      prompt = Enum.map_join(keys, "\n", &Map.fetch!(catalog, &1))
      {:ok, %{stage: stage, prompt: prompt, digest: hash(prompt), parts: keys}}
    else
      :error
    end
  end

  def compose(_, _), do: :error
  defp optional?(key) when is_binary(key), do: String.starts_with?(key, @prefixes)
  defp optional?(_), do: false
end
