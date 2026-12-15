# One Billion Checkboxes

First playable milestone of **One Billion Beats**. Open room 42 in two tabs,
check a box and watch the other tab. Room 43 has its own pattern. No signup,
no audio yet. **All edits disappear when the server or room store restarts.**

## Run locally

Tested with Elixir 1.19 and OTP 28. No database or asset build required.

    mix setup
    mix phx.server

Visit [room 42](http://127.0.0.1:4042/rooms/42). The server listens on loopback
only. Copy link shares a room address, not a snapshot. Tab into the grid,
move with the arrows and press Space to edit. On narrow screens columns 9–16
appear below columns 1–8, with the same underlying IDs.

## Follow one edit

1. [HEEx](lib/beats/page.ex) renders 128 controls. A Datastar GET opens the
   [room stream](lib/beats/stream.ex). It subscribes before reading a snapshot,
   so edits during setup are either included or queued. Editing starts when
   Dstar has patched the initial signals.
2. [Phoenix](lib/beats/room_controller.ex) receives a CSRF-protected POST with
   the offset, desired boolean, store epoch and expected room revision. A
   successful request returns 204, not another copy of the update.
3. [Rooms](lib/beats/rooms.ex) serializes edits and broadcasts accepted changes
   on the room topic. A stale revision returns 409, even for another cell.
   Check the updated grid before retrying. There is no speculative local toggle.
4. Every subscriber, including the sender, gets the changed boolean, count
   and revision via Dstar signal patches. A gap triggers a snapshot. Rejoining
   always reads current state. A store restart closes old streams and changes
   the epoch, so an old edit cannot be applied to the new room.

The [Datastar v1.0.1 client](priv/static/datastar.js) is vendored from the
[Dstar demo](https://github.com/ricotrevisan/dstar-demo) and used with
[Dstar](https://hexdocs.pm/dstar/) on the server.

## Verify it

- `mix check` — format, warnings and ExUnit, including [real HTTP/SSE tests](test/http_test.exs) on an ephemeral port.
- `bash test/browser.sh` — with a clean local server running and agent-browser installed, check four viewport widths and edit in three Chromium tabs. Uses browserq when available.
- `mix run bench/rooms.exs` — in a separate VM, touch 10,000 rooms and measure 100 sequential edits acknowledged by 100 local PubSub listeners. This excludes HTTP, SSE and browser rendering. It cannot establish user capacity.

## What a billion means

7,812,500 rooms × 8 rows × 16 steps = 1,000,000,000 **addressable cells**.
An untouched room costs no map entry; each edited room keeps a 128-bit pattern
as an integer plus metadata. There is one in-memory writer for all rooms.
This is a local prototype, not a claim about a billion concurrent users.

Before a public trial: bound edit rates and retained state, test slow SSE
readers and simultaneous writers under load, and exercise reconnects through
the intended proxy. Before adding audio: preserve patterns across restarts.
