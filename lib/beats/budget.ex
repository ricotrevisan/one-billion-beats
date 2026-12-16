defmodule Beats.Budget do
  @moduledoc "Limits shared by the SSE and LiveView write paths in the single room owner."
  defstruct [:second, writes: 0, created: 0, per_room: %{}]

  @capacity 8192
  @writes 120
  @creates 4
  @room 40

  def admit(budget, id, new?, size, second) do
    window = if budget.second == second, do: budget, else: %__MODULE__{second: second}
    count = Map.get(window.per_room, id, 0)

    cond do
      new? and size >= @capacity ->
        :full

      window.writes >= @writes or count >= @room or (new? and window.created >= @creates) ->
        :limited

      true ->
        {:ok,
         %{
           window
           | writes: window.writes + 1,
             created: window.created + if(new?, do: 1, else: 0),
             per_room: Map.put(window.per_room, id, count + 1)
         }}
    end
  end
end
