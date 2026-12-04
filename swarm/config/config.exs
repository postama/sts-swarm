import Config

config :popcorn,
  app: :spire_swarm,
  exclude_priv: [{:brotli, "**/*"}, {:file_system, "**/*"}]
