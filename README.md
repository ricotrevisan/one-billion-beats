# One Billion Beats

Write a drum loop with someone using the other Phoenix interface. Both edit
one shared pattern, but Dstar uses HTTP + SSE while LiveView uses a connected
view. No account, database service or asset build required.

## Play locally

Tested with Elixir 1.19 and OTP 28.

    mix setup
    mix phx.server

Open [Dstar](http://127.0.0.1:4042/rooms/42) and
[LiveView](http://127.0.0.1:4042/rooms/42?view=live) in different tabs.
Add kicks at steps 1, 5, 9 and 13 in the first. Press Play. In the second,
add snares at 5 and 13. Listen in the first tab. A link points at the mutable
room, not a recording. Local development listens on loopback only.

Use Tab to enter the grid, arrows to move and Space to edit. On narrow screens
steps 9–16 appear below steps 1–8. Switching interfaces reloads the room.
The [audio engine](priv/static/audio.mjs) synthesises eight voices in Web Audio
at 120 BPM. Play, stop, mute and volume are local. Browsers share a pattern,
not a clock. A late edit takes effect on the next unscheduled occurrence.

## Follow a note

Expand **Inspect this room** for client events timed from navigation, or
[compare the running source](http://127.0.0.1:4042/source). The log records
observations in one tab, not a network benchmark.

- [Dstar](lib/beats/room_controller.ex): a POST sets a cell to a desired
  value. HTTP 204 acknowledges it. The [stream](lib/beats/stream.ex) subscribes
  before snapshotting, then sends changes to all viewers including the sender.
- [LiveView](lib/beats/room_live.ex): a click becomes an event. The view updates
  the same [HEEx grid](lib/beats/page.ex) from PubSub messages.
- [Rooms](lib/beats/rooms.ex) serialises writes. A stale revision is rejected,
  not blindly replayed. Edited patterns survive restarts in [local storage](docs/storage.md).
  Use one writer and a persistent directory; never share a directory across nodes.

7,812,500 rooms × 8 rows × 16 steps = 1,000,000,000 **addressable cells**.
This is not a concurrent user count. Untouched rooms need no file. The
[storage and write limits](docs/storage.md) apply equally to both interfaces.
See the [release guide](deploy/README.md) and [local proxy check](docs/proxy-check.md).
Real-device audio and the live public route still need checking.

## Verify

- `mix check` — formatting, compiler warnings, domain, storage and HTTP/SSE tests.
- `node --test test/audio.test.mjs` — timing, live edits and cleanup with a controlled clock.
- `bash test/browser.sh` — with a fresh local server and agent-browser, check both interfaces, playback and layout at four widths. Uses browserq when available.
- `MIX_ENV=test mix run bench/matched.exs` — [Dstar vs LiveView](docs/matched-benchmark.md), including the HEEx change that reversed the result. Requires Node 24.23.0.
- `MIX_ENV=test mix run bench/http.exs` — [HTTP/SSE benchmark](docs/http-benchmark.md), not a head-to-head comparison.
- `MIX_ENV=test mix run bench/rooms.exs` — storage and local PubSub only. Use test mode to avoid touching saved loops.

## Help check the comparison

The optimised LiveView implementation won on latency in the recorded local
run. Dstar sent fewer application bytes, excluding HTTP headers. The study
predates this release. See the [method and both raw runs](docs/matched-benchmark.md)
before quoting it. Independent reruns and reviews of the LiveView code are
welcome: include your revision, environment and JSON Lines output.

Inspired by [LiveBeats](https://github.com/fly-apps/live_beats), [Gems](https://github.com/nbw/gems)
and [Loops with Friends](https://github.com/jeffcole/loops_with_friends).
The [Datastar v1.0.1 client](priv/static/datastar.js) comes from the
[Dstar demo](https://github.com/ricotrevisan/dstar-demo).
