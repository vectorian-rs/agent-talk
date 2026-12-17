defmodule AgentTalk.MixProject do
  use Mix.Project

  def project do
    [app: :agent_talk, version: "0.1.0", elixir: "~> 1.19", deps: deps()]
  end

  def application do
    [extra_applications: [:crypto, :inets], mod: {AgentTalk.Application, []}]
  end

  defp deps do
    [
      {:erlexec, "~> 2.7.0", runtime: false},
      {:exile, "~> 0.15.0", runtime: false},
      {:bandit, "~> 1.14"},
      {:plug, "~> 1.20"},
      {:exqlite, "~> 0.44.0"},
      {:jsv, "~> 0.28.3"}
    ]
  end
end
