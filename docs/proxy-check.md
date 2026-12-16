# Local Caddy acceptance check

From the project root with dependencies set up, Bash, Caddy 2 and Node 24.23.0
on `PATH`:

```sh
MIX_ENV=test mix run bench/proxy.exs
```

If Caddy isn't installed, on Ubuntu you can extract the package without
installing a service. Run this *instead* of the command above:

```sh
(
  set -e
  tmp=$(mktemp -d)
  trap 'rm -rf "$tmp"' EXIT
  (cd "$tmp" && apt-get download caddy && dpkg-deb -x caddy_*.deb dist)
  PATH="$tmp/dist/usr/bin:$PATH" MIX_ENV=test mix run bench/proxy.exs
)
```

Only the package download needs network access. The check has no target URL
option. It requires an in-memory room store and a test endpoint on an OS-assigned
`127.0.0.1` port. It starts a separate HTTP-only Caddy on another loopback
port, with temporary state, no admin listener and a 35-second shutdown timer.
It doesn't reload an existing proxy or use saved rooms.

## What must pass

1. Two clients get complete SSE snapshots of room 42 through Caddy. The check
   suspends one Phoenix stream process after its first frame. This stalls the
   subscriber deterministically: pausing a client alone would let kernel and
   proxy buffers absorb this small workload. The other stream must receive
   each of 80 consecutive one-cell deltas from 80 proxied POSTs, spaced at
   least 30 ms apart. The stalled mailbox must contain at most 64 changes
   and exactly one resync marker. Other messages can occupy slots too.
2. On resume the same stream must deliver its queued deltas followed by a full
   revision-80 snapshot **before another edit**. The other client has cancelled
   its stream. The recovered stream must get the next two ordinary deltas. A
   fresh GET must immediately return a revision-82 snapshot without a further
   POST. Both snapshots are checked against all 128 expected cells, count,
   epoch, revision and online status.
3. The [matched protocol client](../bench/matched.mjs) joins two LiveViews in
   room 43 over WebSocket through the same proxy. It checks acknowledgements
   and both grids after each of three edits.

Expect three `PASS` lines and exit status zero. Missing frames, incorrect
state or timeouts fail the run. This tests application backpressure and manual
reconnection through a real HTTP proxy, not TCP saturation, browser retry
behaviour, TLS, production limits or capacity.
