import Config

secret =
  if config_env() == :prod,
    do: System.fetch_env!("SECRET_KEY_BASE"),
    else: Base.encode64(:crypto.strong_rand_bytes(64))

config :beats, Beats.Endpoint, secret_key_base: secret
