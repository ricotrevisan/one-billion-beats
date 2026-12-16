defmodule Beats.Rooms do
  @moduledoc """
  Single-node, sparse room store. Only a changed room earns a map entry.
  Serialize writes and broadcasts together to give each topic one order.
  """
  use GenServer
  import Bitwise
  alias Beats.RoomStore

  @last 7_812_500
  @empty %{bits: 0, revision: 0, count: 0}
  def last, do: @last
  def topic(id), do: "room:#{id}"
  def global(id, offset) when id in 1..@last and offset in 0..127, do: (id - 1) * 128 + offset + 1
  def locate(n) when n in 1..1_000_000_000, do: {div(n - 1, 128) + 1, rem(n - 1, 128)}
  def checked?(room, offset), do: (room.bits &&& 1 <<< offset) != 0

  def start_link(_), do: GenServer.start_link(__MODULE__, nil, name: __MODULE__)
  def snapshot(id) when id in 1..@last, do: GenServer.call(__MODULE__, {:read, id})

  def set(id, offset, value, epoch, revision)
      when id in 1..@last and offset in 0..127 and is_boolean(value) and is_binary(epoch) and
             is_integer(revision) and revision >= 0 do
    GenServer.call(__MODULE__, {:set, id, offset, value, epoch, revision})
  end

  def set(_, _, _, _, _), do: :invalid

  @impl true
  def init(_) do
    dir = Application.fetch_env!(:beats, :data_dir)
    epoch = Base.url_encode64(:crypto.strong_rand_bytes(12))
    {:ok, %{epoch: epoch, rooms: RoomStore.load!(dir), dir: dir, budget: %Beats.Budget{}}}
  end

  @impl true
  def handle_call({:read, id}, _, state) do
    room = Map.get(state.rooms, id, @empty)
    {:reply, Map.put(room, :epoch, state.epoch), state}
  end

  def handle_call({:set, id, offset, value, epoch, revision}, _, state) do
    room = Map.get(state.rooms, id, @empty)

    cond do
      epoch != state.epoch or revision != room.revision ->
        {:reply, :stale, state}

      checked?(room, offset) == value ->
        {:reply, :ok, state}

      true ->
        case reserve(state, id) do
          {:ok, budget} -> commit(%{state | budget: budget}, room, id, offset, value)
          error -> {:reply, error, state}
        end
    end
  end

  # In-memory mode is exclusively for tests and the recorded benchmark.
  defp reserve(%{dir: :memory} = state, _), do: {:ok, state.budget}

  defp reserve(state, id) do
    Beats.Budget.admit(
      state.budget,
      id,
      not Map.has_key?(state.rooms, id),
      map_size(state.rooms),
      System.monotonic_time(:second)
    )
  end

  defp commit(state, room, id, offset, value) do
    next = %{
      bits: bxor(room.bits, 1 <<< offset),
      revision: room.revision + 1,
      count: room.count + if(value, do: 1, else: -1)
    }

    :ok = RoomStore.save!(state.dir, id, next)
    event = {:changed, id, next.revision, offset, value, next.count}
    :ok = Phoenix.PubSub.local_broadcast(Beats.PubSub, topic(id), event)
    {:reply, :ok, put_in(state.rooms[id], next)}
  end
end
