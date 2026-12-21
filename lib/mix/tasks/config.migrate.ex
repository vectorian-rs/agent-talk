defmodule Mix.Tasks.Config.Migrate do
  use Mix.Task
  alias AgentTalk.{Config, Prompts}

  @shortdoc "Convert a private config.json to config.toml without replacing either file"
  @requirements ["compile"]

  @impl true
  def run([]), do: run([Path.rootname(Config.path()) <> ".json"])

  def run([source]) do
    source = Path.expand(source)
    target = Path.rootname(source) <> ".toml"

    with {:ok, bytes} <- Config.read_private(source),
         {:ok, %{} = config} <- Config.decode_json(bytes),
         {:ok, toml} <- TomlElixir.encode(config),
         {:ok, ^config} <- TomlElixir.decode(toml) do
      publish!(target, toml)
      Mix.shell().info("Created #{target}. The JSON file is unchanged.")
    else
      _ -> Mix.raise("Expected a private JSON configuration that converts losslessly to TOML")
    end
  end

  def run(_), do: Mix.raise("Usage: mix config.migrate [path/to/config.json]")

  defp publish!(target, toml) do
    tmp = target <> ".tmp"
    File.write!(tmp, "", [:exclusive])

    try do
      File.chmod!(tmp, 0o600)
      File.write!(tmp, toml)
      Config.load!(Prompts.load("prompts"), tmp)
      File.ln!(tmp, target)
    after
      File.rm!(tmp)
    end
  end
end
