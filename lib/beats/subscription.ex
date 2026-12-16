defmodule Beats.Subscription do
  @moduledoc """
  Cap pending room notifications even while an SSE writer is blocked in chunk/2.
  Only the room owner publishes. On overflow queue one resync marker, then skip
  changes until the listener asks the owner for a fresh authoritative snapshot.
  """
  @behaviour Phoenix.PubSub.Sender

  def subscribe(id) do
    latch = :atomics.new(1, [])

    :ok =
      Phoenix.PubSub.subscribe(Beats.PubSub, Beats.Rooms.topic(id), sender: {__MODULE__, latch})
  end

  @impl true
  def send(pid, latch, event, state) do
    if :atomics.get(latch, 1) == 0 do
      case Process.info(pid, :message_queue_len) do
        nil ->
          :ok

        {:message_queue_len, n} when n >= 64 ->
          :atomics.put(latch, 1, 1)
          send(pid, {:resync, latch})

        _ ->
          send(pid, event)
      end
    end

    state
  end

  def resume(latch), do: :atomics.put(latch, 1, 0)
end
