defmodule Beats.Endpoint do
  use Phoenix.Endpoint, otp_app: :beats
  plug Plug.Static, at: "/", from: :beats, only: ~w(app.js app.css datastar.js)
  plug Plug.Parsers, parsers: [:json], json_decoder: Jason, length: 4096
  plug Plug.Session, store: :cookie, key: "_beats", signing_salt: "rooms-v1", same_site: "Lax"
  plug Beats.Router
end
