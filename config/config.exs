import Config

config :agent_talk,
  serve: config_env() != :test,
  catalog_digest: "086b051db85bd7034640612b1a850e4b90853b22c95242c74ea2e2e1e807a404"
