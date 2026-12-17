import Config

config :agent_talk,
  serve: config_env() != :test,
  catalog_digest: "c1173e52a5b445fbe9d654d835d38d7244b63de28b9395fffa17f4d180b91f34"
