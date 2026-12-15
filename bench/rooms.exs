# No network, SSE or browser: measure the store and local PubSub in isolation.
alias Beats.Rooms

epoch = Rooms.snapshot(1).epoch

memory = fn ->
  pid = Process.whereis(Rooms)
  :erlang.garbage_collect(pid)
  {:memory, bytes} = Process.info(pid, :memory)
  bytes
end

before = memory.()

{elapsed, _} =
  :timer.tc(fn ->
    for id <- 1..10_000, reduce: :ok do
      :ok -> :ok = Rooms.set(id, 127, true, epoch, 0)
    end
  end)

IO.inspect(%{rooms: 10_000, elapsed_us: elapsed, owner_delta_bytes: memory.() - before})

parent = self()

listeners =
  for _ <- 1..100 do
    Task.async(fn ->
      Phoenix.PubSub.subscribe(Beats.PubSub, Rooms.topic(42))
      send(parent, :ready)

      for seq <- 2..101 do
        receive do
          {:changed, 42, ^seq, 0, _, _} -> send(parent, {:seen, seq})
        after
          5000 -> raise "missed edit"
        end
      end
    end)
  end

for _ <- listeners do
  receive do
    :ready -> :ok
  after
    5000 -> raise "subscriber did not start"
  end
end

samples =
  for seq <- 2..101 do
    {us, _} =
      :timer.tc(fn ->
        :ok = Rooms.set(42, 0, rem(seq, 2) == 0, epoch, seq - 1)

        for _ <- listeners do
          receive do
            {:seen, ^seq} -> :ok
          after
            5000 -> raise "missing acknowledgement"
          end
        end
      end)

    us
  end

Task.await_many(listeners)

IO.inspect(%{
  listeners: 100,
  edits: 100,
  all_ack_median_us: (Enum.at(Enum.sort(samples), 49) + Enum.at(Enum.sort(samples), 50)) / 2,
  all_ack_p95_us: Enum.at(Enum.sort(samples), 94)
})
