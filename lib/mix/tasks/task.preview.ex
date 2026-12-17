defmodule Mix.Tasks.Task.Preview do
  use Mix.Task
  alias AgentTalk.{Prompts, TaskDefinition}
  @shortdoc "Validate ordered v1 task files and preview one task without running it"

  def run(["--json" | args]), do: preview(args, :json)
  def run(args), do: preview(args, :text)

  defp preview([project, id | paths], format) when paths != [] do
    Mix.Task.run("compile")
    tasks = Enum.map(paths, &read!/1)
    result = TaskDefinition.preview!(Prompts.load("prompts"), read!(project), tasks, id)

    case format do
      :text -> IO.write(result.input)
      :json -> IO.puts(JSON.encode!(result))
    end
  rescue
    e in [ArgumentError, File.Error] -> Mix.raise(Exception.message(e))
  end

  defp preview(_, _),
    do: Mix.raise("usage: mix task.preview [--json] PROJECT.json ID TASK.json ...")

  defp read!(path) do
    case File.open!(path, [:read, :binary], &IO.binread(&1, 65_537)) do
      bytes when is_binary(bytes) and byte_size(bytes) <= 65_536 -> Prompts.decode_unique!(bytes)
      _ -> Mix.raise("expected a nonempty JSON file up to 64 KiB: #{path}")
    end
  end
end
