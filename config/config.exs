import Config
config :agent_talk, serve: config_env() != :test, catalog: "ad2aebb85ee4-config.json"
