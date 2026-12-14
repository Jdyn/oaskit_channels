import Config

if config_env() == :test do
  config :logger, level: :warning

  config :oaskit_channels, Example.Endpoint, pubsub_server: Example.PubSub, server: false
  config :oaskit_channels, Example.NewsEndpoint, pubsub_server: Example.PubSub, server: false
  config :oaskit_channels, validate_outbound: true
end
