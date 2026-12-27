defmodule Mix.Tasks.AgentTalk.Status do
  use Mix.Task
  alias AgentTalk.{Project, Server, Status}

  @shortdoc "Show the current project configuration in the terminal or with --web"
  @requirements ["app.start"]

  def run([]) do
    Project.load!() |> Status.text() |> IO.puts()
  rescue
    error in ArgumentError -> Mix.raise(Exception.message(error))
  end

  def run(["--web"]) do
    {:ok, _} = Bandit.start_link(plug: Server, ip: {127, 0, 0, 1}, port: 4000)
    Mix.shell().info("http://127.0.0.1:4000/status")
    Process.sleep(:infinity)
  end

  def run(_), do: Mix.raise("Usage: mix agent_talk.status [--web]")
end
