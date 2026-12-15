defmodule Beats.Router do
  use Phoenix.Router

  pipeline :browser do
    plug :fetch_session
    plug :protect_from_forgery
    plug :put_secure_browser_headers
  end

  scope "/", Beats do
    pipe_through :browser
    get "/", RoomController, :index
    get "/source", RoomController, :source
    get "/rooms/:id", RoomController, :show
    get "/rooms/:id/stream", RoomController, :stream
    post "/rooms/:id/cells", RoomController, :edit
  end
end
