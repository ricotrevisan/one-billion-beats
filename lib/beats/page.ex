defmodule Beats.Page do
  use Phoenix.Component
  alias Beats.Rooms

  @voices ~w(Kick Snare Hat Clap Tom Rim Bass Chime)
  def render(assigns) do
    ~H"""
    <!DOCTYPE html>
    <html lang="en">
      <head>
        <meta charset="utf-8" />
        <meta name="viewport" content="width=device-width,initial-scale=1" />
        <meta name="csrf-token" content={@csrf} />
        <title>Room {@id} · One Billion Beats</title>
        <link rel="stylesheet" href="/app.css" />
        <script type="module" src="/app.js">
        </script>
      </head>
      <body data-engine={@engine}>
        <main>
          <header>
            <h1>
              <svg aria-hidden="true" viewBox="0 0 34 34"><rect width="34" height="34" rx="5"/><path d="M7 19v7m7-18v18m7-13v13m7-9v9" /></svg>One Billion Beats
            </h1>
            <div class="engine">
              <a href={path(@id, :dstar)} aria-current={@engine == :dstar && "page"}>Dstar</a><a
                href={path(@id, :live)}
                aria-current={@engine == :live && "page"}
              >LiveView</a>
            </div>
          </header>
          <section class="title" aria-label="Room">
            <h2>Room {group(@id)}</h2>
            <button id="copy" type="button">Copy link</button>
          </section>
          <p>Tap a pad to add a note. Share the room to play together.</p>
          <div class="transport">
            <button id="play" disabled>▶ Play</button><strong>120 BPM</strong>
            <div class="level">
              <button id="mute" aria-pressed="false">Mute</button><input
                type="range"
                min="0"
                max="100"
                value="55"
                id="volume"
                aria-label="Playback volume"
              />
            </div>
          </div>
          <%= if @engine == :live do %>
            {live_render(@conn, Beats.RoomLive, session: %{"room" => @id})}
          <% else %>
            <.grid id={@id} engine={:dstar} room={nil} online={false} />
          <% end %>
          <p id="notice" role="status"></p>
          <nav aria-label="Browse rooms">
            <a href={path(if(@id == 1, do: @last, else: @id - 1), @engine)} aria-label="Previous room">←
            <span>Previous</span></a>
            <a href={path(@random, @engine)}>Random room</a>
            <a href={path(if(@id == @last, do: 1, else: @id + 1), @engine)} aria-label="Next room"><span>Next</span>
            →</a>
          </nav>
          <details id="inspect">
            <summary>
              Inspect this room · {if @engine == :live,
                do: "LiveView / WebSocket",
                else: "Dstar / HTTP + SSE"}
            </summary>
            <p>
              Boxes {group(Rooms.global(@id, 0))}–{group(Rooms.global(@id, 127))} of 1,000,000,000. Switch interfaces above to join the same room. Only the pattern is shared. Your playhead and volume stay on this device.
            </p>
            <ol id="trace" aria-label="Latest client events"></ol>
            <a href="/source">Compare the Elixir handlers →</a>
          </details>
          <footer>
            <span>Anyone with the link can edit this loop.</span><a href="https://hexdocs.pm/dstar/">Built with Dstar ↗</a>
          </footer>
        </main>
      </body>
    </html>
    """
  end

  def grid(assigns) do
    assigns = assign(assigns, :voices, Enum.with_index(@voices))

    ~H"""
    <div
      id="room"
      data-signals={
        @engine == :dstar && Jason.encode!(%{online: false, count: 0, revision: 0, epoch: ""})
      }
      data-init={@engine == :dstar && subscribe(@id)}
      data-on:resume={@engine == :dstar && subscribe(@id)}
    >
      <div class="ledger">
        <span
          id="status"
          role="status"
          data-live={to_string(@online)}
          data-attr:data-live={@engine == :dstar && "$online.toString()"}
          data-text={@engine == :dstar && "$online ? 'Live' : 'Connecting…'"}
        >{if @online, do: "Live", else: "Connecting…"}</span>
        <span><strong id="count" data-text={@engine == :dstar && "$count"}>{if @room,
          do: @room.count,
          else: 0}</strong>
        / 128 notes · rev
        <span id="revision" data-text={@engine == :dstar && "$revision"}>{if @room,
          do: @room.revision,
          else: 0}</span></span>
      </div>
      <div id="grid" role="group" aria-label="Shared pattern">
        <div :for={part <- 0..1} class="bank">
          <div class="row steps" aria-hidden="true">
            <b></b><span :for={col <- (part * 8)..(part * 8 + 7)} data-step={col}>{col + 1}</span>
          </div>
          <div :for={{voice, row} <- @voices} class="row">
            <b>{voice}</b>
            <%= for {col, offset, checked} <- pads(@room, row, part) do %>
              <button
                type="button"
                id={"box-#{offset}"}
                role="checkbox"
                disabled={!@online}
                data-step={col}
                aria-label={"#{voice}, step #{col+1}"}
                {cell(@engine,checked,@id,offset)}
              >
                <svg viewBox="0 0 28 28" aria-hidden="true"><path d="M5 14l6 7L24 6" /></svg>
              </button>
            <% end %>
          </div>
        </div>
      </div>
    </div>
    """
  end

  defp subscribe(id),
    do: "@get('/rooms/#{id}/stream', {payload: {}, retry: 'always', openWhenHidden: true})"

  # Give HEEx the individual booleans to track, rather than making every
  # button's attributes depend on the whole room revision.
  defp pads(room, row, part) do
    for col <- (part * 8)..(part * 8 + 7) do
      offset = row * 16 + col
      {col, offset, room && Rooms.checked?(room, offset)}
    end
  end

  defp cell(:live, checked, _, offset) do
    %{
      "aria-checked" => to_string(checked),
      "phx-click" => "set",
      "phx-value-offset" => offset,
      "phx-value-checked" => to_string(!checked)
    }
  end

  defp cell(:dstar, _, id, offset) do
    %{
      "aria-checked" => "false",
      "data-attr:disabled" => "!$online",
      "data-attr:aria-checked" => "Boolean($c#{offset}).toString()",
      "data-on:click" =>
        "@post('/rooms/#{id}/cells', {headers: {'x-csrf-token': document.querySelector('meta[name=csrf-token]').content}, payload: {offset: #{offset}, value: !$c#{offset}, revision: $revision, epoch: $epoch}})"
    }
  end

  defp path(id, :live), do: "/rooms/#{id}?view=live"
  defp path(id, :dstar), do: "/rooms/#{id}"
  defp group(n), do: Regex.replace(~r/([0-9])(?=(?:[0-9]{3})+$)/, to_string(n), "\\1,")
end
