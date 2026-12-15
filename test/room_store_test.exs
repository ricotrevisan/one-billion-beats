defmodule Beats.RoomStoreTest do
  use ExUnit.Case, async: true
  alias Beats.{Rooms, RoomStore}

  @moduletag :tmp_dir

  test "only edited rooms are restored, including cleared patterns", %{tmp_dir: root} do
    dir = Path.join(root, "rooms")
    assert RoomStore.load!(dir) == %{}
    assert File.ls!(dir) == []

    first = %{bits: 1, count: 1, revision: 1}
    cleared = %{bits: 0, count: 0, revision: 2}
    full = %{bits: Integer.pow(2, 128) - 1, count: 128, revision: 128}
    :ok = RoomStore.save!(dir, 1, first)
    :ok = RoomStore.save!(dir, Rooms.last(), full)
    :ok = RoomStore.save!(dir, 1, cleared)
    assert RoomStore.load!(dir) == %{1 => cleared, Rooms.last() => full}
    assert length(File.ls!(dir)) == 2
  end

  test "an interrupted replacement leaves the last committed snapshot readable", %{tmp_dir: dir} do
    room = %{bits: 1, count: 1, revision: 1}
    :ok = RoomStore.save!(dir, 7, room)
    File.write!(Path.join(dir, "7.room.tmp"), "partial")
    assert RoomStore.load!(dir) == %{7 => room}
  end

  test "corruption fails startup instead of quietly resetting a room", %{tmp_dir: dir} do
    :ok = RoomStore.save!(dir, 7, %{bits: 1, count: 1, revision: 1})
    path = Path.join(dir, "7.room")
    <<prefix::binary-size(31), 1, crc::32>> = File.read!(path)
    File.write!(path, <<prefix::binary, 0, crc::32>>)
    assert_raise RuntimeError, ~r/Invalid room snapshot/, fn -> RoomStore.load!(dir) end
  end
end
