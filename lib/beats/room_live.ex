defmodule Beats.RoomLive do
  use Phoenix.LiveView, layout: false
  alias Beats.Rooms

  @impl true
  def mount(_, %{"room" => id}, socket) do
    if connected?(socket) do
      Process.monitor(Rooms)
      Beats.Subscription.subscribe(id)
    end

    {:ok, assign(socket, id: id, room: Rooms.snapshot(id), online: connected?(socket))}
  end

  @impl true
  def render(assigns) do
    ~H"""
    <Beats.Page.grid id={@id} engine={:live} room={@room} online={@online} />
    """
  end

  @impl true
  def handle_event("set", %{"offset" => raw} = params, socket) when is_binary(raw) do
    room = socket.assigns.room

    result =
      with {offset, ""} <- Integer.parse(raw),
           value when value in ["true", "false"] <- params["checked"] do
        Rooms.set(socket.assigns.id, offset, value == "true", room.epoch, room.revision)
      else
        _ -> :invalid
      end

    case result do
      :ok ->
        {:noreply, push_event(socket, "ack", %{offset: params["offset"]})}

      error when error in [:limited, :full] ->
        {:noreply, push_event(socket, "refused", %{reason: error})}

      _ ->
        {:noreply, socket |> refresh() |> push_event("conflict", %{})}
    end
  end

  def handle_event("set", _, socket), do: {:noreply, push_event(socket, "conflict", %{})}

  @impl true
  def handle_info({:resync, latch}, socket) do
    Beats.Subscription.resume(latch)
    {:noreply, refresh(socket)}
  end

  def handle_info(
        {:changed, id, seq, offset, value, count},
        %{assigns: %{id: id, room: room}} = socket
      ) do
    cond do
      seq <= room.revision ->
        {:noreply, socket}

      seq == room.revision + 1 ->
        mask = Bitwise.bsl(1, offset)

        bits =
          if value,
            do: Bitwise.bor(room.bits, mask),
            else: Bitwise.band(room.bits, Bitwise.bnot(mask))

        {:noreply, assign(socket, :room, %{room | bits: bits, count: count, revision: seq})}

      true ->
        {:noreply, refresh(socket)}
    end
  end

  def handle_info({:DOWN, _, :process, _, _}, socket), do: {:stop, :shutdown, socket}

  defp refresh(socket), do: assign(socket, :room, Rooms.snapshot(socket.assigns.id))
end
