# One editor, three spectators: Dstar and LiveView

**One HEEx change reversed the delivery result.** In the first run, Dstar
reached four viewers sooner. After the LiveView template tracked each pad
independently, LiveView both acknowledged the edit and delivered the change
sooner in a second run. Dstar still sent fewer application bytes. Neither run
measures when a note appears on screen or plays through a speaker.

## Current grid: track one pad at a time

The original grid passed the entire room to the helper for each button.
Changing the revision invalidated attributes on all 128 buttons. Now
[the grid](../lib/beats/page.ex) passes an individual checked boolean via
the comprehension. LiveView can leave unchanged attributes out of the diff.
The client merges those sparse updates before validating all 128 controls.
The Dstar edit and signal protocol did not change.

[Second run](matched-sparse.jsonl): eight trials, 320 measured edits, 1,280
validated updates, all final patterns correct. Median of four trials per
interface, in milliseconds (p50 / p95); payloads per 40 measured edits.

| Interface | Acknowledgement | Writer update | Last of four updates | Application bytes |
| --- | ---: | ---: | ---: | ---: |
| Dstar | 3.32 / 3.97 | 3.06 / 3.75 | 3.34 / 3.92 | 15,903 |
| LiveView | 1.88 / 2.28 | 2.54 / 3.20 | 2.83 / 3.38 | 48,793 |

LiveView’s 48,793 bytes include 5,093 for edits, 4,636 for replies and
39,064 for pushes. Its reduction from 2,436,477 bytes is repeatable for this
sequence. Timing is noisier: these are separate runs on a shared host, not
an estimate of a production latency difference. In particular, **HTTP headers
are excluded**. Do not turn the payload ratio into a bandwidth claim.

## Reproduce from the project root

Use the locked Mix dependencies and Node 24.23.0 (built-in WebSocket and HTTP;
no npm packages). No running service or browser is required.

```sh
export MIX_ENV=test
mix deps.get --check-locked
mix compile --warnings-as-errors
mix run --no-compile bench/matched.exs > matched.jsonl
```

The [runner](../bench/matched.exs) requires in-memory storage, configured port
zero and the actual Phoenix test listener on `127.0.0.1`. It starts a separate
[Node client](../bench/matched.mjs) per trial with environment proxies disabled.
Each trial has a 12-second deadline. A failed command means **discard the
partial file**; there are no retries, reconnects or replacement samples.

## What runs

- Four pairs, alternating which interface goes first: DL, LD, DL, LD. One
  server VM, a fresh empty room per trial (51–58), no mixed rooms. Each of
  four viewers loads its own page and opens a live connection with its own
  session. Setup, snapshots and five warm-up edits are excluded from timing.
- One viewer toggles the same deterministic sequence of offsets in every
  trial, including both banks, setting and clearing notes. Forty measured
  edits target 50 ms between starts. The next edit always waits for the
  previous acknowledgement and **all four** validated pushes. No catch-up
  bursts. Median observed start interval was 49.93 ms for Dstar and 49.94 ms
  for LiveView. This is paced, not a throughput test.
- [Dstar](../lib/beats/room_controller.ex): JSON POST with epoch, previous
  revision, offset and value, plus cookie and CSRF header. Require HTTP 204
  and check POST socket reuse after the first warm-up. Each persistent
  [SSE stream](../lib/beats/stream.ex) must start online with the same epoch
  and 128 clear cells. Reassemble complete events across chunks and require
  exactly the expected changed cell, count and revision on every update.
- [LiveView](../lib/beats/room_live.ex): join the page's topic over WebSocket
  (Phoenix serializer 2.0.0), then send a `set` click; the connected view
  supplies the epoch and revision. Require a successful matching `phx_reply`
  with `ack` for that offset, then a separate `diff` for the writer as well
  as each spectator. Check the initial live grid and every diff against the
  expected revision, count, 128 offsets, checked states and next click values.
  The decoder intentionally depends on [this grid's](../lib/beats/page.ex)
  HEEx slots, not a general LiveView renderer. Update it if the template or
  protocol changes; the merger assumes fixed row and column positions.
- Both paths use the same `Beats.Rooms` and PubSub. After each trial Elixir
  independently replays the toggles as XORs and checks the server snapshot:
  revision 45, count 11 and the exact 128-bit pattern. A missing, invalid or
  out-of-order expected message fails the trial. Clients close after the last
  update, so this does not check for late duplicates after teardown.

## Original grid: baseline before the fix

To reproduce the original grid and matching client use commit `76a0137`.

App `c25e401`, Elixir 1.19.5 / OTP 28, Phoenix 1.8.19, LiveView 1.2.17,
Dstar 0.3.3, Bandit 1.16.0, Node 24.23.0, Linux 6.8, Intel i7-3615QM,
eight online BEAM schedulers. Test logging at warning. All eight trials
passed: **320 measured edits, 1,280 validated pushes, zero rejected edits or
missing updates**. [Raw runs and medians](matched-results.jsonl).

Times in **milliseconds, p50 / p95**. Each trial has 40 samples per column;
nearest ranks 20 and 38, then the median of the four trial values (mean of
the middle two). No pooling. The short tails are especially noisy.

| Interface | Writer acknowledgement | Writer update | Last of four updates |
| --- | ---: | ---: | ---: |
| Dstar | 3.34 / 4.05 | 2.78 / 3.48 | 3.22 / 4.16 |
| LiveView | 1.82 / 2.06 | 5.33 / 7.34 | 6.58 / 7.67 |

Timers start just before initiating the POST or sending the encoded WebSocket
message. Node timestamps HTTP response end, complete SSE events and WebSocket
messages with its monotonic clock. JSON parsing and grid validation wait until
all messages arrive. The last-update time includes the sender **but not the
acknowledgement**. The SSE event can arrive before the 204.

**Example, first measured edit** (sessions, epoch and topic omitted): from
revision 5, set offset 38 on. In room 51 the writer saw the SSE patch for
revision 6, count 6 at +1,332 µs; all four had it by +1,488 µs; the 204 came
at +1,992 µs. Room 52 acknowledged the same click at +933 µs and the last
diff arrived at +2,828 µs. One example is not a percentile.

**Application bytes per 40-edit trial**, identical totals across repeats.

| Interface | Edits sent | Replies | All pushes including sender | Total |
| --- | ---: | ---: | ---: | ---: |
| Dstar | 2,691 | 0 | 13,212 | 15,903 |
| LiveView | 5,093 | 4,636 | 2,426,748 | 2,436,477 |

Count UTF-8 HTTP bodies, entire SSE events including separators, and entire
WebSocket text messages including Phoenix envelopes. **Not wire bytes**:
no HTTP headers (including cookies, CSRF, status and 204 headers), chunk or
WebSocket framing, TCP, setup or warm-up. This omission particularly favors
Dstar's per-edit HTTP exchange. Loopback HTTP/1.1, no TLS or compression.

The original LiveView grid emitted dynamic attributes for **all 128 buttons**
for one edit; Dstar sends one cell and two counters. This is a property of
these implementations, not a minimum LiveView payload. Try finer-grained
compression settings before extrapolating. A connected
LiveView is attractive for quick command feedback with view state on the
server; small explicit SSE patches suit this sparse grid's spectator updates.

Both processes share a busy machine; Node dispatches all viewers on one event
loop. Server caches and lingering SSE tasks can cross trials, though topics
are distinct. No browser origin checks, DOM work, playback, WAN, disk, CPU or
memory measurements, competing writers, reconnects or capacity claims. These
numbers are separate from the [Dstar-only benchmark](http-benchmark.md).

### Reading the JSON Lines

First line: plan, including the warm-up prefix. Next eight: trials in execution
order. Each sample is `[start_gap_us, ack_us, sender_us, all_us, request_B,
reply_B, pushes_B]`; the first gap starts at the last warm-up edit. Final two
lines: per-interface medians in the same column order, with a p50 and p95 for
each time column followed by the three byte totals.
