import Config

config :beats, Beats.Endpoint,
  adapter: Bandit.PhoenixAdapter,
  check_origin: ["http://127.0.0.1:4042", "http://localhost:4042"],
  http: [ip: {127, 0, 0, 1}, port: if(config_env() == :test, do: 0, else: 4042)],
  live_view: [signing_salt: "beats_view_v1"],
  pubsub_server: Beats.PubSub,
  render_errors: [formats: [html: Beats.ErrorHTML], layout: false]

config :phoenix, :json_library, Jason

if config_env() == :test do
  config :beats, Beats.Endpoint, server: true
  config :logger, level: :warning
end
