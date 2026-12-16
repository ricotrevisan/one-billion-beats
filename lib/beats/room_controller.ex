defmodule Beats.RoomController do
  use Phoenix.Controller, formats: [:html], layouts: []
  alias Beats.Rooms
  plug :load_room when action in [:show, :edit, :stream]

  defp load_room(conn, _) do
    case Integer.parse(conn.path_params["id"]) do
      {id, ""} when id > 0 and id <= 7_812_500 -> assign(conn, :room, id)
      _ -> conn |> send_resp(404, "Room not found") |> halt()
    end
  end

  def source(conn, _), do: html(conn, Phoenix.HTML.Safe.to_iodata(Beats.Source.render(%{})))
  def index(conn, _), do: redirect(conn, to: "/rooms/42")

  def show(conn, _) do
    id = conn.assigns.room

    page =
      Beats.Page.render(%{
        id: id,
        last: Rooms.last(),
        random: :rand.uniform(Rooms.last()),
        csrf: get_csrf_token(),
        conn: conn,
        engine: if(conn.query_params["view"] == "live", do: :live, else: :dstar)
      })

    html(conn, Phoenix.HTML.Safe.to_iodata(page))
  end

  def stream(conn, _), do: Beats.Stream.open(conn, conn.assigns.room)

  def edit(conn, _) do
    data = conn.body_params

    case Rooms.set(
           conn.assigns.room,
           data["offset"],
           data["value"],
           data["epoch"],
           data["revision"]
         ) do
      :ok ->
        send_resp(conn, 204, "")

      :stale ->
        send_resp(conn, 409, "Refresh room")

      :invalid ->
        send_resp(conn, 400, "Invalid edit")

      :limited ->
        conn |> put_resp_header("retry-after", "1") |> send_resp(429, "Try again next second")

      :full ->
        send_resp(conn, 507, "Room storage full")
    end
  end
end
