defmodule Beats.Application do
  use Application

  @impl true
  def start(_, _) do
    children = [{Phoenix.PubSub, name: Beats.PubSub}, Beats.Rooms, Beats.Endpoint]
    Supervisor.start_link(children, strategy: :one_for_one, name: Beats.Supervisor)
  end
end
