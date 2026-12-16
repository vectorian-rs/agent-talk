defmodule AgentTalk.Application do
  use Application

  def start(_type, _args) do
    children = if Application.fetch_env!(:agent_talk, :serve), do: server(), else: []
    Supervisor.start_link(children, strategy: :rest_for_one, name: AgentTalk.Supervisor)
  end

  defp server do
    File.mkdir_p!("data")
    catalog = AgentTalk.Prompts.load("prompts")

    [
      {AgentTalk.Store, "data/attempts.sqlite3"},
      {Bandit, plug: {AgentTalk.Web, catalog}, ip: {127, 0, 0, 1}, port: 4737}
    ]
  end
end
