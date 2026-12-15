# MIX_ENV=test mix run bench/http.exs
unless Mix.env() == :test, do: raise("Run with MIX_ENV=test")

defmodule Beats.HttpBench do
  @warmup 5
  @timeout 5_000

  def run do
    :memory = Application.fetch_env!(:beats, :data_dir)
    0 = Beats.Endpoint.config(:http)[:port]
    {:ok, {{127, 0, 0, 1}, port}} = Beats.Endpoint.server_info(:http)

    client =
      Req.new(
        base_url: "http://127.0.0.1:#{port}",
        retry: false,
        redirect: false,
        receive_timeout: @timeout
      )

    scenario(client, :hot, [42], 16, 100)
    scenario(client, :distributed, [43, 44, 45, 46], 4, 25)
  end

  defp scenario(client, name, ids, viewers, edits) do
    parent = self()
    rooms = for id <- ids, do: Task.async(fn -> room(parent, client, id, viewers, edits) end)
    setup = collect(rooms, :ready) |> List.flatten()
    started = now()
    for room <- rooms, do: send(room.pid, :start)
    samples = Task.await_many(rooms, 15_000) |> List.flatten()
    elapsed = now() - started

    IO.inspect(%{
      scenario: name,
      rooms: length(ids),
      viewers_per_room: viewers,
      warmup_per_room: @warmup,
      edits: length(samples),
      patches: length(samples) * viewers,
      edits_per_sec: round(length(samples) * 1_000_000 / elapsed),
      page_us: stats(setup, :page),
      snapshot_us: stats(setup, :snapshot),
      post_204_us: stats(samples, :post),
      sender_sse_us: stats(samples, :sender),
      all_sse_us: stats(samples, :all)
    })
  end

  defp room(parent, client, id, viewers, edits) do
    writer = self()
    path = "/rooms/#{id}"
    offset = rem(id, 128)
    total = @warmup + edits

    readers =
      for _ <- 1..viewers, do: Task.async(fn -> watch(writer, client, path, offset, total) end)

    setup = collect(readers, :snapshot)
    [%{epoch: epoch, headers: headers} | _] = setup
    true = Enum.all?(setup, &(&1.epoch == epoch))

    edit = fn revision ->
      payload = %{
        epoch: epoch,
        revision: revision - 1,
        offset: offset,
        value: rem(revision, 2) == 1
      }

      started = now()
      %{status: 204} = Req.post!(client, url: path <> "/cells", headers: headers, json: payload)
      post = now() - started
      times = collect(readers, revision)
      %{post: post, sender: hd(times) - started, all: Enum.max(times) - started}
    end

    Enum.each(1..@warmup, edit)
    send(parent, {self(), :ready, Enum.map(setup, &Map.take(&1, [:page, :snapshot]))})

    receive do
      :start -> :ok
    after
      @timeout -> raise "room #{id} timed out waiting for start"
    end

    samples = Enum.map((@warmup + 1)..total, edit)
    Task.await_many(readers, @timeout)
    samples
  end

  defp watch(writer, client, path, offset, total) do
    started = now()
    %{status: 200} = page = Req.get!(client, url: path)
    page_us = now() - started
    [_, csrf] = Regex.run(~r/name="csrf-token"\s+content="([^"]+)"/, page.body)
    [cookie | _] = Req.Response.get_header(page, "set-cookie")
    headers = [{"cookie", hd(String.split(cookie, ";"))}, {"x-csrf-token", csrf}]

    opened = now()

    %{status: 200} =
      stream = Req.get!(client, url: path <> "/stream", headers: headers, into: :self)

    ["text/event-stream" <> _] = Req.Response.get_header(stream, "content-type")

    # A transport chunk can split an SSE frame or contain several of them.
    stream.body
    |> Stream.transform("", fn chunk, tail ->
      {rest, frames} = List.pop_at(String.split(tail <> chunk, "\n\n"), -1)
      {frames, rest}
    end)
    |> Stream.flat_map(&Dstar.Test.sse_events/1)
    |> Stream.take(total + 1)
    |> Stream.with_index()
    |> Enum.each(fn {%{type: "datastar-patch-signals", data: ["signals " <> json]}, revision} ->
      signals = Jason.decode!(json)

      if revision == 0 do
        %{"epoch" => epoch, "revision" => 0, "online" => true, "count" => 0} = signals
        true = Enum.all?(0..127, &(signals["c#{&1}"] == false))
        setup = %{epoch: epoch, headers: headers, page: page_us, snapshot: now() - opened}
        send(writer, {self(), :snapshot, setup})
      else
        count = rem(revision, 2)
        expected = %{"revision" => revision, "count" => count, "c#{offset}" => count == 1}
        ^expected = signals
        send(writer, {self(), revision, now()})
      end
    end)
  end

  # Preserve registration order: the first reader owns the POST session.
  defp collect(tasks, tag) do
    for %{pid: pid} <- tasks do
      receive do
        {^pid, ^tag, value} -> value
      after
        @timeout -> raise "missing #{tag} from #{inspect(pid)}"
      end
    end
  end

  defp stats(samples, key) do
    sorted = Enum.sort(Enum.map(samples, &Map.fetch!(&1, key)))
    n = length(sorted)

    %{
      p50: Enum.at(sorted, ceil(0.50 * n) - 1),
      p95: Enum.at(sorted, ceil(0.95 * n) - 1),
      max: List.last(sorted)
    }
  end

  defp now, do: System.monotonic_time(:microsecond)
end

Beats.HttpBench.run()
