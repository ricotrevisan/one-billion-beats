# MIX_ENV=test mix run bench/proxy.exs
unless Mix.env() == :test, do: raise("Run with MIX_ENV=test")

defmodule Beats.ProxyCheck do
  import ExUnit.Assertions
  alias Beats.Rooms

  @room 42
  @path "/rooms/#{@room}"
  @backlog 64
  @edits 80

  def run do
    :memory = Application.fetch_env!(:beats, :data_dir)
    0 = Beats.Endpoint.config(:http)[:port]
    {:ok, {{127, 0, 0, 1}, upstream}} = Beats.Endpoint.server_info(:http)
    {:ok, socket} = :gen_tcp.listen(0, ip: {127, 0, 0, 1})
    {:ok, port} = :inet.port(socket)
    :ok = :gen_tcp.close(socket)
    proxy = caddy(port, upstream)

    try do
      client =
        Req.new(
          base_url: "http://127.0.0.1:#{port}",
          retry: false,
          redirect: false,
          receive_timeout: 5_000
        )

      assert Enum.any?(1..100, fn _ ->
               Process.sleep(30)
               match?({:ok, %{status: 200, body: "ready"}}, Req.get(client, url: "/ready"))
             end),
             "Caddy did not start on loopback"

      Task.await(Task.async(fn -> sse(client) end), 12_000)
      websocket(port)
    after
      Port.close(proxy)
    end
  end

  # Bash owns the disposable proxy. EOF (including a VM exit) or a hard
  # deadline tears it down. Don't touch an existing Caddy admin API or state.
  defp caddy(port, upstream) do
    unless System.find_executable("caddy"), do: raise("Put Caddy 2 on PATH")

    script = """
    set -eu
    tmp=$(mktemp -d)
    export XDG_CONFIG_HOME="$tmp" XDG_DATA_HOME="$tmp"
    caddy run --adapter caddyfile --config /dev/stdin <<'CADDY' &
    {
      admin off
      auto_https off
    }
    http://127.0.0.1:#{port} {
      bind 127.0.0.1
      respond /ready ready
      reverse_proxy 127.0.0.1:#{upstream}
    }
    CADDY
    pid=$!
    trap 'kill "$pid" 2>/dev/null || true; wait "$pid" || true; rm -rf "$tmp"' EXIT
    read -r -t 35 || true
    """

    Port.open({:spawn_executable, System.find_executable("bash")}, [
      :exit_status,
      :stderr_to_stdout,
      args: ["-c", script]
    ])
  end

  defp sse(client) do
    %{status: 200} = page = Req.get!(client, url: @path)
    [_, csrf] = Regex.run(~r/name="csrf-token"\s+content="([^"]+)"/, page.body)
    [cookie | _] = Req.Response.get_header(page, "set-cookie")
    headers = [{"cookie", hd(String.split(cookie, ";"))}, {"x-csrf-token", csrf}]
    epoch = Rooms.snapshot(@room).epoch

    slow = watch(client, @edits + 2)
    assert next(slow) == snapshot(epoch, 0)
    [{pid, _}] = Registry.lookup(Beats.PubSub, Rooms.topic(@room))
    fast = watch(client, @edits)
    assert next(fast) == snapshot(epoch, 0)

    # Block the real SSE writer, not just a client behind TCP and Caddy buffers.
    true = :erlang.suspend_process(pid)

    queued =
      try do
        for rev <- 1..@edits do
          edit(client, headers, epoch, rev)
          assert next(fast) == delta(rev)
        end

        Task.await(fast)
        # Bandit can already have non-room messages in its mailbox.
        {:messages, messages} = Process.info(pid, :messages)
        changes = Enum.count(messages, &match?({:changed, @room, _, _, _, _}, &1))
        assert changes in 1..@backlog
        assert Enum.count(messages, &match?({:resync, _}, &1)) == 1
        changes
      after
        :erlang.resume_process(pid)
      end

    for rev <- 1..queued, do: assert(next(slow) == delta(rev))
    assert next(slow) == snapshot(epoch, @edits)

    IO.puts(
      "PASS SSE: #{@edits} live deltas, #{queued} queued + one resync, snapshot at #{@edits} without another edit"
    )

    # The fast client has cancelled its stream. The recovered stream must
    # receive ordinary patches again; a new connection must start with all cells.
    for rev <- (@edits + 1)..(@edits + 2) do
      edit(client, headers, epoch, rev)
      assert next(slow) == delta(rev)
    end

    Task.await(slow)
    rejoined = watch(client, @edits + 2)
    assert next(rejoined) == snapshot(epoch, @edits + 2)
    Task.await(rejoined)

    IO.puts(
      "PASS SSE: live again, rejoin after two missed edits returned snapshot at #{@edits + 2}"
    )
  end

  defp edit(client, headers, epoch, rev) do
    Process.sleep(30)
    payload = %{offset: rev - 1, value: true, revision: rev - 1, epoch: epoch}
    response = Req.post!(client, url: @path <> "/cells", headers: headers, json: payload)
    assert response.status == 204
  end

  defp delta(rev), do: %{"c#{rev - 1}" => true, "revision" => rev, "count" => rev}

  defp snapshot(epoch, rev) do
    cells = Map.new(0..127, &{"c#{&1}", &1 < rev})
    Map.merge(cells, %{"revision" => rev, "count" => rev, "epoch" => epoch, "online" => true})
  end

  defp watch(client, final_revision) do
    parent = self()

    Task.async(fn ->
      %{status: 200} =
        stream = Req.get!(client, url: @path <> "/stream", into: :self, receive_timeout: 12_000)

      ["text/event-stream" <> _] = Req.Response.get_header(stream, "content-type")

      stream.body
      |> Stream.transform("", fn chunk, tail ->
        {rest, complete} = List.pop_at(String.split(tail <> chunk, "\n\n"), -1)
        {complete, rest}
      end)
      |> Stream.flat_map(&Dstar.Test.sse_events/1)
      |> Enum.reduce_while(:ok, fn %{type: "datastar-patch-signals", data: ["signals " <> json]},
                                   _ ->
        patch = Jason.decode!(json)
        send(parent, {self(), patch})
        if patch["revision"] == final_revision, do: {:halt, :ok}, else: {:cont, :ok}
      end)
    end)
  end

  defp next(%Task{pid: pid}) do
    receive do
      {^pid, patch} -> patch
    after
      3_000 -> raise "missing SSE patch from #{inspect(pid)}"
    end
  end

  defp websocket(port) do
    plan = %{viewers: 2, warmup: 0, interval_ms: 50, offsets: [0, 127, 0]}

    args = [
      "--no-use-env-proxy",
      Path.join(__DIR__, "matched.mjs"),
      to_string(port),
      "live",
      "43",
      Jason.encode!(plan)
    ]

    {output, 0} = System.cmd("node", args)
    %{"engine" => "live", "samples" => [_, _, _]} = Jason.decode!(output)
    IO.puts("PASS WebSocket: two LiveView joins, three edit acknowledgements and grid updates")
  end
end

Beats.ProxyCheck.run()
