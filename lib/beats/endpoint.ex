defmodule Beats.Endpoint do
  use Phoenix.Endpoint, otp_app: :beats

  socket "/live", Phoenix.LiveView.Socket,
    websocket: [
      connect_info: [
        session: [store: :cookie, key: "_beats", signing_salt: "rooms-v1", same_site: "Lax"]
      ]
    ]

  plug Plug.Static, at: "/", from: :phoenix, only: ~w(phoenix.mjs)
  plug Plug.Static, at: "/", from: :phoenix_live_view, only: ~w(phoenix_live_view.esm.js)
  plug Plug.Static, at: "/", from: :beats, only: ~w(app.js app.css datastar.js audio.mjs)
  plug Plug.Parsers, parsers: [:json], json_decoder: Jason, length: 4096
  plug Plug.Session, store: :cookie, key: "_beats", signing_salt: "rooms-v1", same_site: "Lax"
  plug Beats.Router
end
