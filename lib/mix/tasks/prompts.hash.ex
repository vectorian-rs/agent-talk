defmodule Mix.Tasks.Prompts.Hash do
  use Mix.Task
  alias AgentTalk.Prompts
  @shortdoc "Publish a new catalog from an optional config draft and unprefixed Markdown drafts"

  def run(args) do
    Mix.Task.run("compile")

    digest =
      case args do
        [] -> publish!("prompts")
        [draft] -> publish!("prompts", File.read!(draft))
        _ -> Mix.raise("usage: mix prompts.hash [config-draft.json]")
      end

    Mix.shell().info(
      "Review #{Prompts.config_name(digest)}. Set catalog_digest to #{digest} in config/config.exs and remove the drafts."
    )
  end

  def publish!(root, draft \\ nil) do
    source =
      draft || Prompts.config_bytes!(root, Application.fetch_env!(:agent_talk, :catalog_digest))

    config = Prompts.decode_config!(source)

    drafts =
      Path.wildcard(Path.join(root, "*/*.md"))
      |> Enum.reject(&Regex.match?(~r/^[a-f0-9]{12}-/, Path.basename(&1)))

    updated = Enum.reduce(drafts, config, &publish/2)
    bytes = canonical(updated) <> "\n"
    catalog = Prompts.validate!(root, bytes)
    write_once(Path.join(root, catalog.config), bytes)
    catalog.config_digest
  end

  defp canonical(value) when is_map(value) do
    entries =
      Enum.sort(value)
      |> Enum.map_join(",\n", fn {k, v} -> JSON.encode!(k) <> ": " <> canonical(v) end)

    "{\n  " <> String.replace(entries, "\n", "\n  ") <> "\n}"
  end

  defp canonical(value), do: JSON.encode!(value)

  defp publish(path, config) do
    unless File.lstat!(Path.dirname(path)).type == :directory and
             File.lstat!(path).type == :regular,
           do: Mix.raise("invalid draft: #{path}")

    body = File.read!(path)
    hash = Prompts.hash(body)
    folder = Path.basename(Path.dirname(path))
    file = Path.basename(path)
    target = folder <> "/" <> String.slice(hash, 0, 12) <> "-" <> file
    write_once(Path.join(Path.dirname(path), Path.basename(target)), body)

    update_in(config["files"], fn files ->
      files
      |> Map.reject(fn {name, _} ->
        String.replace(name, ~r|/[a-f0-9]{12}-|, "/") == folder <> "/" <> file
      end)
      |> Map.put(target, hash)
    end)
  end

  defp write_once(path, bytes) do
    # A same-directory hard link exposes complete bytes without replacing an existing name.
    tmp = path <> "." <> Base.encode16(:crypto.strong_rand_bytes(12)) <> ".tmp"

    try do
      File.write!(tmp, bytes, [:exclusive])

      case File.ln(tmp, path) do
        :ok ->
          :ok

        {:error, :eexist} ->
          unless File.lstat!(path).type == :regular and File.read!(path) == bytes,
            do: Mix.raise("content conflict: #{path}")

        {:error, reason} ->
          Mix.raise("#{path}: #{reason}")
      end
    after
      File.rm(tmp)
    end
  end
end
