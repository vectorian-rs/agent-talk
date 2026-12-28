defmodule AgentTalk.MixProject do
  use Mix.Project

  def project do
    [
      app: :agent_talk,
      version: "0.1.0",
      elixir: "~> 1.19",
      deps: [
        {:toml_elixir, "~> 3.3"},
        {:bandit, "~> 1.16"},
        {:plug, "~> 1.20"},
        {:exqlite, "0.44.0"}
      ]
    ]
  end

  def application, do: [extra_applications: [:crypto, :eex, :logger]]
end
