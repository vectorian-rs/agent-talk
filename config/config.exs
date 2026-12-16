import Config

config :agent_talk,
  serve: config_env() != :test,
  catalog_digest: "4ca9ec1f3083ed1f8c4e51764e9b94f129df2a541aa5841337031b80dca67505"
