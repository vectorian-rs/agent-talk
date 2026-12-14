import Config
config :agent_talk, serve: config_env() != :test, catalog: "4155704749c9-config.json"
