defmodule Mix.Tasks.Prompts.Hash do
  use Mix.Task
  alias AgentTalk.Prompts
  @shortdoc "Publish a new catalog from an optional config draft and unprefixed Markdown drafts"

  def run(args) do
    Mix.Task.run("compile")

    source =
      case args do
        [] -> Path.join("prompts", Application.fetch_env!(:agent_talk, :catalog))
        [draft] -> draft
        _ -> Mix.raise("usage: mix prompts.hash [config-draft.json]")
      end

    config = File.read!(source) |> JSON.decode!()

    drafts =
      Path.wildcard("prompts/*/*.md")
      |> Enum.reject(&Regex.match?(~r/^[a-f0-9]{12}-/, Path.basename(&1)))

    updated = Enum.reduce(drafts, config, &publish/2)
    bytes = canonical(updated) <> "\n"
    name = String.slice(Prompts.hash(bytes), 0, 12) <> "-config.json"
    write_once(Path.join("prompts", name), bytes)
    Prompts.load("prompts", name)
    Mix.shell().info("Review #{name}. Select it in config/config.exs and remove the drafts.")
  end

  defp canonical(value) when is_map(value) do
    entries =
      Enum.sort(value)
      |> Enum.map_join(",\n", fn {k, v} -> JSON.encode!(k) <> ": " <> canonical(v) end)

    "{\n  " <> String.replace(entries, "\n", "\n  ") <> "\n}"
  end

  defp canonical(value), do: JSON.encode!(value)

  defp publish(path, config) do
    body = File.read!(path)
    hash = Prompts.hash(body)
    folder = Path.basename(Path.dirname(path))
    file = Path.basename(path)
    target = folder <> "/" <> String.slice(hash, 0, 12) <> "-" <> file
    write_once(Path.join("prompts", target), body)

    update_in(config["files"], fn files ->
      files
      |> Map.reject(fn {name, _} ->
        String.replace(name, ~r|/[a-f0-9]{12}-|, "/") == folder <> "/" <> file
      end)
      |> Map.put(target, hash)
    end)
  end

  defp write_once(path, bytes) do
    case File.write(path, bytes, [:exclusive]) do
      :ok ->
        :ok

      {:error, :eexist} ->
        if File.read!(path) != bytes, do: Mix.raise("content conflict: #{path}")

      {:error, reason} ->
        Mix.raise("#{path}: #{reason}")
    end
  end
end
