import Config

config :agent_talk,
  serve: config_env() != :test,
  catalog_digest: "55fb8f4e4a6206ae9ae64b16c8fdcee12337741d3c3db3e753528ac5d1e638d1"
