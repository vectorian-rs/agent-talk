defmodule AgentTalk.Application do
  use Application

  def start(_type, _args) do
    children = if Application.fetch_env!(:agent_talk, :serve), do: server(), else: []
    Supervisor.start_link(children, strategy: :rest_for_one, name: AgentTalk.Supervisor)
  end

  defp server do
    config = AgentTalk.Prompts.load("prompts") |> AgentTalk.Config.load!()
    File.mkdir_p!("data")

    [
      AgentTalk.Runner.Group,
      {AgentTalk.Store, {"data/attempts.sqlite3", config.otlp_port}},
      {Task.Supervisor, name: AgentTalk.Workers},
      {Bandit, plug: {AgentTalk.Web, config}, ip: {127, 0, 0, 1}, port: 4737},
      AgentTalk.OTLP.supervisor()
    ]
  end
end
