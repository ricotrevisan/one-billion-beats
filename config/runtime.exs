import Config

data_dir =
  if config_env() == :test,
    do: :memory,
    else: Path.expand(System.get_env("BEATS_DATA_DIR", "data"))

config :beats, :data_dir, data_dir

if config_env() == :prod do
  host = System.get_env("PHX_HOST", "beats.nocode-to-knowcode.com")
  secret = System.fetch_env!("SECRET_KEY_BASE")

  if byte_size(secret) < 64, do: raise("SECRET_KEY_BASE must be at least 64 bytes")

  config :beats, Beats.Endpoint,
    server: true,
    secret_key_base: secret,
    url: [scheme: "https", host: host, port: 443],
    check_origin: ["https://#{host}"],
    http: [
      ip: {0, 0, 0, 0},
      port: String.to_integer(System.get_env("PORT", "3000")),
      thousand_island_options: [num_acceptors: 8, num_connections: 64]
    ]
else
  config :beats, Beats.Endpoint, secret_key_base: Base.encode64(:crypto.strong_rand_bytes(64))
end
