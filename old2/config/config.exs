import Config

config :agent_talk,
  serve: config_env() != :test,
  catalog_digest: "c717fd2e12d4da6015bbf6bf5021da8b1ad7ba75d9862621c1100bbb6cda2059"
