import Config

config :agent_talk,
  serve: config_env() != :test,
  catalog_digest: "75c88d4b98fc50e1de6ccbc8776df68901d0967b949f558a677e90b91cc231ef"
