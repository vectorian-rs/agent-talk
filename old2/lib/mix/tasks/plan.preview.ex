defmodule Mix.Tasks.Plan.Preview do
  use Mix.Task
  alias AgentTalk.{Plan, Prompts}
  @shortdoc "Validate a local plan and print one task without starting the hub"

  def run([project, plan, id]) do
    Mix.Task.run("compile")
    catalog = Prompts.load("prompts")
    preview = Plan.preview!(catalog, read!(project), read!(plan), id)
    IO.puts(JSON.encode!(preview))
  rescue
    e in ArgumentError -> Mix.raise(e.message)
  end

  def run(_), do: Mix.raise("usage: mix plan.preview PROJECT.json PLAN.json ID")

  defp read!(file) do
    file |> File.read!() |> Prompts.decode_unique!()
  end
end
