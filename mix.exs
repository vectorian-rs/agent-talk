defmodule AgentTalk.MixProject do
  use Mix.Project

  def project do
    [app: :agent_talk, version: "0.1.0", elixir: "~> 1.18", deps: deps()]
  end

  def application do
    [extra_applications: [:crypto], mod: {AgentTalk.Application, []}]
  end

  defp deps do
    [
      {:bandit, "~> 1.14"},
      {:plug, "~> 1.20"},
      {:exqlite, "~> 0.44.0"}
    ]
  end
end
