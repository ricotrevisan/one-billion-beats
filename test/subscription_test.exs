defmodule Beats.SubscriptionTest do
  use ExUnit.Case
  alias Beats.{Rooms, Subscription}

  test "an unread subscription stops queueing, catches up, then receives live edits again" do
    id = 555
    room = Rooms.snapshot(id)
    :ok = Subscription.subscribe(id)

    for revision <- 0..199 do
      assert :ok = Rooms.set(id, 0, rem(revision, 2) == 0, room.epoch, revision)
    end

    for seq <- 1..64 do
      assert_received {:changed, ^id, ^seq, 0, _, _}
    end

    assert_received {:resync, latch}
    refute_received {:changed, ^id, _, _, _, _}
    refute_received {:resync, _}
    :ok = Subscription.resume(latch)
    assert %{revision: 200, count: 0} = Rooms.snapshot(id)
    assert :ok = Rooms.set(id, 0, true, room.epoch, 200)
    assert_received {:changed, ^id, 201, 0, true, 1}
  end
end
