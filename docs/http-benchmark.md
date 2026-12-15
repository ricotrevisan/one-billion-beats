# Local HTTP + SSE benchmark

Run from the project root after setup:

```sh
MIX_ENV=test mix run bench/http.exs
```

[The script](../bench/http.exs) uses Req over TCP to the Phoenix/Bandit test
server started by that command. It checks for in-memory storage, port 0 and
an actual loopback listener before sending requests. No running dev server,
external URL or browser is needed. Each invocation starts with empty rooms.

## Workload and checks

- **Hot:** 16 viewers in room 42, one writer, 100 measured edits.
- **Distributed:** four viewers in each of rooms 43–46. Four writers run
  concurrently, one per room, with 25 measured edits each. This is still one node.

Each viewer fetches its own HTML page and opens `/rooms/:id/stream` with its
session cookie. Before editing, every stream must deliver an online snapshot
with 128 unchecked cells, zero count and revision, and a common epoch in the
room. The first viewer in each room supplies the cookie and CSRF token for
JSON POSTs to `/rooms/:id/cells`. Each writer toggles a different cell, sending
the epoch and previous revision. It waits for both HTTP 204 and every viewer's
matching update before sending another edit.

Readers reassemble SSE frames across HTTP chunks, decode Dstar signal patches
and check the exact cell, value, count and next revision. Bad responses,
missing updates or timeouts fail the run; there are no retries or redirects.
The readers stop after the last expected patch. Five edits per room warm up
the write path before all writers start the measured phase together.

## Reading the output

Times are monotonic microseconds, reported as nearest-rank p50, p95 and max.
`page_us` measures the HTML GET; `snapshot_us` runs from the stream GET through
snapshot validation. These are 16 setup samples each, not part of edit latency.
The hot scenario always goes first and pays cold-start costs.

All three edit timers start immediately before the POST:

- `post_204_us`: when Req returns the 204.
- `sender_sse_us`: when the posting viewer validates the patch.
- `all_sse_us`: the last validation in that room, **including the sender**.

Readers timestamp independently, so SSE can beat the 204. Each metric has one
sample per edit, pooled across rooms. `edits_per_sec` divides 100 by elapsed
wall time from releasing the writers until they finish, including waiting for
readers to exit. `patches` counts measured deliveries, not snapshots or warmups.

## Example run

Elixir 1.19.5, OTP 28, Intel i7-3615QM, eight online schedulers. One run on a
shared Linux host; latency columns show **p50 / p95 in µs**.

| Scenario | Patches | Edits/s | POST 204 | Sender SSE | All SSE |
| --- | ---: | ---: | ---: | ---: | ---: |
| Hot | 1,600 | 203 | 2,545 / 9,441 | 2,425 / 11,279 | 3,102 / 13,309 |
| Distributed | 400 | 516 | 1,601 / 36,996 | 1,726 / 37,263 | 1,989 / 43,475 |

These are **not capacity estimates**. Both the client and server compete for
the same VM's schedulers. The distributed case changes both write concurrency
and recipients per edit. The wait between edits limits offered load, and short
runs are sensitive to other work on the host. Repeat on a quiet machine before
comparing changes. This excludes disk persistence, TLS, proxies, network distance,
browser processing and painting. It does not exercise slow readers, reconnects,
competing writers in one room or sustained overload.
