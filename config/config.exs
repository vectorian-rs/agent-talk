import Config

config :agent_talk,
  serve: config_env() != :test,
  catalog_digest: "ad2aebb85ee4b12c91ea22bf7ea79b2abfba4dad55b902b8481e8d24278291e4"
