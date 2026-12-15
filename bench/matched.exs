# MIX_ENV=test mix run bench/matched.exs
unless Mix.env() == :test, do: raise("Run with MIX_ENV=test")

defmodule Beats.MatchedBench do
  @motif [0, 20, 8, 28, 34, 38, 42, 46, 64, 84, 104, 127, 0, 20, 34, 38]
  @plan %{viewers: 4, warmup: 5, interval_ms: 50, offsets: Enum.take(Stream.cycle(@motif), 45)}

  def run do
    :memory = Application.fetch_env!(:beats, :data_dir)
    0 = Beats.Endpoint.config(:http)[:port]
    {:ok, {{127, 0, 0, 1}, port}} = Beats.Endpoint.server_info(:http)

    IO.puts(Jason.encode!(@plan))

    ~w(dstar live live dstar dstar live live dstar)
    |> Enum.with_index(51)
    |> Enum.map(fn {engine, room} -> trial(port, engine, room) end)
    |> Enum.group_by(& &1["engine"])
    |> Enum.each(fn {engine, runs} ->
      medians = runs |> Enum.map(&stats(&1["samples"])) |> Enum.zip_with(&median/1)
      IO.puts(Jason.encode!(%{engine: engine, medians: medians}))
    end)
  end

  defp trial(port, engine, room) do
    args = [
      "--no-use-env-proxy",
      Path.join(__DIR__, "matched.mjs"),
      Integer.to_string(port),
      engine,
      Integer.to_string(room),
      Jason.encode!(@plan)
    ]

    {output, 0} = System.cmd("node", args)
    verify_room!(room)
    IO.puts(String.trim(output))
    Jason.decode!(output)
  end

  # p50 and p95 per time column (nearest rank), totals per byte column.
  defp stats(samples) do
    {times, bytes} = Enum.split(Enum.zip_with(samples, & &1), 4)
    n = length(samples)

    latencies =
      for column <- times, q <- [0.50, 0.95] do
        Enum.at(Enum.sort(column), ceil(n * q) - 1)
      end

    latencies ++ Enum.map(bytes, &Enum.sum/1)
  end

  defp median(values) do
    [_, b, c, _] = Enum.sort(values)
    (b + c) / 2
  end

  defp verify_room!(room) do
    bits =
      Enum.reduce(@plan.offsets, 0, fn offset, bits ->
        Bitwise.bxor(bits, Bitwise.bsl(1, offset))
      end)

    revision = length(@plan.offsets)
    count = Enum.sum(Integer.digits(bits, 2))
    %{bits: ^bits, count: ^count, revision: ^revision} = Beats.Rooms.snapshot(room)
  end
end

Beats.MatchedBench.run()
