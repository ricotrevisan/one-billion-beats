defmodule Beats.Source do
  use Phoenix.Component
  @files ~w(room_controller.ex stream.ex room_live.ex rooms.ex)
  for name <- @files do
    @external_resource Path.join(__DIR__, name)
  end

  @sources for name <- @files, do: {name, File.read!(Path.join(__DIR__, name))}
  def render(_) do
    assigns = %{sources: @sources}

    ~H"""
    <!DOCTYPE html>
    <html lang="en">
      <head>
        <meta charset="utf-8" /><meta name="viewport" content="width=device-width,initial-scale=1" />
        <title>Follow a note · One Billion Beats</title><link rel="stylesheet" href="/app.css" />
      </head>
      <body>
        <main>
          <header>
            <h1>Follow a note</h1><a href="/rooms/42">Play room 42</a>
          </header>
          <section class="title">
            <h2>Two paths, one loop</h2>
          </section>
          <p>
            Dstar posts a change to the controller. The stream sends a signal patch to every listener, including the sender. LiveView receives an event and updates the rendered grid from the same PubSub topic.
          </p>
          <details :for={{name, source} <- @sources} open>
            <summary>lib/beats/{name}</summary><pre><code>{source}</code></pre>
          </details>
        </main>
      </body>
    </html>
    """
  end
end
