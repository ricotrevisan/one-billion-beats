defmodule Beats.Page do
  use Phoenix.Component
  alias Beats.Rooms

  def render(assigns) do
    ~H"""
    <!DOCTYPE html>
    <html lang="en">
      <head>
        <meta charset="utf-8" />
        <meta name="viewport" content="width=device-width,initial-scale=1" />
        <meta name="csrf-token" content={@csrf} />
        <title>Room {@id} · One Billion Checkboxes</title>
        <link rel="stylesheet" href="/app.css" />
        <script type="module" src="/app.js">
        </script>
      </head>
      <body>
        <main
          id="room"
          data-signals={Jason.encode!(%{online: false, count: 0, revision: 0, epoch: ""})}
          data-init={"@get('/rooms/#{@id}/stream', {payload: {}, retry: 'always', openWhenHidden: true})"}
        >
          <header>
            <h1><span class="stamp" aria-hidden="true">✓</span> One Billion Checkboxes</h1>
            <span
              id="status"
              role="status"
              data-attr:data-live="$online.toString()"
              data-text="$online ? 'Live' : 'Connecting…'"
            >Connecting…</span>
          </header>
          <section aria-label="Room controls">
            <div class="title">
              <h2>Room {group(@id)}</h2>
              <button id="copy" type="button">Copy link</button>
            </div>
            <p>Check a box. Everyone in this room sees it change.</p>
          </section>
          <div class="sheet">
            <div class="ledger">
              <span>Boxes {group(Rooms.global(@id, 0))}–{group(Rooms.global(@id, 127))}</span>
              <span><strong id="count" data-text="$count">0</strong> / 128 checked</span>
            </div>
            <div id="grid" role="group" aria-label="Shared checkboxes">
              <div :for={part <- 0..1} class="bank">
                <div :for={row <- 0..7} class="row">
                  <%= for col <- (part*8)..(part*8+7) do %>
                    <% offset = row * 16 + col %>
                    <button
                      type="button"
                      id={"box-#{offset}"}
                      role="checkbox"
                      aria-checked="false"
                      disabled
                      aria-label={"Box #{Rooms.global(@id,offset)}, row #{row+1}, column #{col+1}"}
                      data-attr:disabled="!$online"
                      data-attr:aria-checked={"Boolean($c#{offset}).toString()"}
                      data-on:click={edit(@id, offset)}
                    >
                      <svg viewBox="0 0 28 28" aria-hidden="true"><path d="M5 14l6 7L24 6" /></svg>
                    </button>
                  <% end %>
                </div>
              </div>
            </div>
          </div>
          <p id="notice" role="status"></p>
          <nav aria-label="Browse rooms">
            <a href={"/rooms/#{if @id == 1, do: @last, else: @id-1}"} aria-label="Previous room">←
            <span>Previous</span></a>
            <a href={"/rooms/#{@random}"}>Random room</a>
            <a href={"/rooms/#{if @id == @last, do: 1, else: @id+1}"} aria-label="Next room"><span>Next</span>
            →</a>
          </nav>
          <footer>
            <span>Anyone with the link can edit. Rooms reset on server restart.</span>
            <a href="https://hexdocs.pm/dstar/">Built with Dstar ↗</a>
          </footer>
        </main>
      </body>
    </html>
    """
  end

  defp edit(id, offset) do
    "@post('/rooms/#{id}/cells', {headers: {'x-csrf-token': document.querySelector('meta[name=csrf-token]').content}, payload: {offset: #{offset}, value: !$c#{offset}, revision: $revision, epoch: $epoch}})"
  end

  defp group(n),
    do:
      n
      |> Integer.to_charlist()
      |> Enum.reverse()
      |> Enum.chunk_every(3)
      |> Enum.intersperse(~c",")
      |> List.flatten()
      |> Enum.reverse()
      |> List.to_string()
end
