defmodule Beats.Stream do
  @moduledoc "One subscription per viewer. Only this stream writes authoritative cell signals."
  alias Beats.Rooms
  import Plug.Conn

  def open(conn, id) do
    owner = Process.monitor(Rooms)
    topic = Rooms.topic(id)
    :ok = Beats.Subscription.subscribe(id)

    try do
      conn |> put_resp_header("x-accel-buffering", "no") |> Dstar.start() |> snapshot(id, owner)
    after
      Process.demonitor(owner, [:flush])
      Phoenix.PubSub.unsubscribe(Beats.PubSub, topic)
    end
  end

  defp snapshot(conn, id, owner) do
    room = Rooms.snapshot(id)
    cells = for offset <- 0..127, into: %{}, do: {"c#{offset}", Rooms.checked?(room, offset)}

    signals =
      Map.merge(cells, %{
        count: room.count,
        revision: room.revision,
        epoch: room.epoch,
        online: true
      })

    emit(conn, id, owner, room.revision, signals)
  end

  defp emit(conn, id, owner, revision, signals) do
    case chunk(conn, Dstar.Signals.format_patch(signals)) do
      {:ok, conn} -> listen(conn, id, owner, revision)
      {:error, _} -> conn
    end
  end

  defp listen(conn, id, owner, revision) do
    receive do
      {:DOWN, ^owner, :process, _, _} ->
        conn

      {:resync, latch} ->
        Beats.Subscription.resume(latch)
        snapshot(conn, id, owner)

      {:changed, ^id, seq, _, _, _} when seq <= revision ->
        listen(conn, id, owner, revision)

      {:changed, ^id, seq, offset, value, count} when seq == revision + 1 ->
        emit(conn, id, owner, seq, %{"c#{offset}" => value, count: count, revision: seq})

      {:changed, ^id, _, _, _, _} ->
        snapshot(conn, id, owner)
    after
      10_000 ->
        case Dstar.SSE.check_connection(conn) do
          {:ok, conn} -> listen(conn, id, owner, revision)
          {:error, conn} -> conn
        end
    end
  end
end
