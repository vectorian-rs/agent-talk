defmodule AgentTalk.Application do
  use Application

  @port 4737

  def start(_type, _args) do
    serve? = Application.fetch_env!(:agent_talk, :serve)
    children = if serve?, do: server(), else: []

    with {:ok, _} = started <-
           Supervisor.start_link(children, strategy: :rest_for_one, name: AgentTalk.Supervisor) do
      if serve?, do: IO.puts("Agent Talk: http://127.0.0.1:#{@port}/")
      started
    end
  end

  defp server do
    config = AgentTalk.Prompts.load("prompts") |> AgentTalk.Config.load!()
    File.mkdir_p!("data")

    [
      AgentTalk.Runner.Group,
      {AgentTalk.Store, {"data/attempts.sqlite3", config}},
      {Task.Supervisor, name: AgentTalk.Workers},
      {Bandit,
       plug: {AgentTalk.Web, config}, ip: {127, 0, 0, 1}, port: @port, startup_log: false},
      AgentTalk.OTLP.supervisor()
    ]
  end
end
