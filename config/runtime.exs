import Config

data_dir =
  if config_env() == :test,
    do: :memory,
    else: Path.expand(System.get_env("BEATS_DATA_DIR", "data"))

config :beats, :data_dir, data_dir

secret =
  if config_env() == :prod,
    do: System.fetch_env!("SECRET_KEY_BASE"),
    else: Base.encode64(:crypto.strong_rand_bytes(64))

config :beats, Beats.Endpoint, secret_key_base: secret
