import Config

config :agent_talk,
  serve: config_env() != :test,
  catalog_digest: "53a0661f0d1a73116b0f5f784ae8214288e7c840e262072e294d1dd17f8e2822"
