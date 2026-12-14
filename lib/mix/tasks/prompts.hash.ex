defmodule Mix.Tasks.Prompts.Hash do
  use Mix.Task
  @shortdoc "Rename prompt files using the first 12 hex digits of their SHA-256"
  def run([]) do
    Mix.Task.run("compile")

    for path <- Path.wildcard("prompts/*/*.md") do
      slug = String.replace(Path.basename(path), ~r/\A[a-f0-9]{12}-/, "")
      prefix = File.read!(path) |> AgentTalk.Prompts.hash() |> String.slice(0, 12)
      target = Path.join(Path.dirname(path), prefix <> "-" <> slug)

      if path != target do
        if File.exists?(target), do: Mix.raise("duplicate prompt: #{target}")
        File.rename!(path, target)
      end
    end

    AgentTalk.Prompts.load("prompts")
    :ok
  end
end
