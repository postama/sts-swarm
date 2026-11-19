defmodule Spire.CombatStats do
  @moduledoc "Public combat-lifetime resource history, separate from current HP and turn counts."
  defstruct hp_lost: 0
  def fields, do: [:hp_lost]
  def unit(:hp_lost), do: :hp

  def new(options \\ []) do
    stats = struct!(__MODULE__, options)

    unless is_integer(stats.hp_lost) and stats.hp_lost >= 0,
      do: raise(ArgumentError, "combat HP loss must be nonnegative")

    stats
  end

  def get(state, actor) do
    _ = Spire.State.actor!(state, actor)
    Map.get(state.combat_stats, actor, %__MODULE__{})
  end

  def record_window(state, events) do
    Enum.reduce(events, state, fn
      %{type: :hp_lost} = event, state ->
        stats = get(state, event.actor)
        stats = %{stats | hp_lost: stats.hp_lost + Spire.Quantity.evaluate(event.amount, state)}
        %{state | combat_stats: Map.put(state.combat_stats, event.actor, stats)}

      _, state ->
        state
    end)
  end

  def observe(state),
    do: Map.new(state.actors, fn {id, _} -> {id, Map.from_struct(get(state, id))} end)
end
