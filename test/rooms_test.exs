defmodule Beats.RoomsTest do
  use ExUnit.Case
  alias Beats.Rooms

  test "room boundaries round trip" do
    for {global, id, offset} <- [
          {1, 1, 0},
          {128, 1, 127},
          {129, 2, 0},
          {1_000_000_000, 7_812_500, 127}
        ] do
      assert Rooms.locate(global) == {id, offset}
      assert Rooms.global(id, offset) == global
    end
  end

  test "one accepted revision per race; same value is a no-op" do
    room = Rooms.snapshot(80)

    outcomes =
      0..15
      |> Task.async_stream(fn i -> Rooms.set(80, i, true, room.epoch, 0) end)
      |> Enum.frequencies()

    assert outcomes == %{{:ok, :ok} => 1, {:ok, :stale} => 15}
    assert %{revision: 1, count: 1} = updated = Rooms.snapshot(80)
    offset = Enum.find(0..15, &Rooms.checked?(updated, &1))
    assert Rooms.set(80, offset, true, room.epoch, 1) == :ok
    assert Rooms.snapshot(80) == updated
  end

  test "bad input never mutates the last room" do
    id = Rooms.last()
    room = Rooms.snapshot(id)

    for {n, offset, value} <- [
          {id + 1, 0, true},
          {0, 1, true},
          {id, -1, true},
          {id, 128, true},
          {id, 1, "true"}
        ] do
      assert :invalid == Rooms.set(n, offset, value, room.epoch, 0)
    end

    assert Rooms.snapshot(id) == room
    assert :ok == Rooms.set(id, 127, true, room.epoch, 0)
    assert Rooms.checked?(Rooms.snapshot(id), 127)
  end
end
