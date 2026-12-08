defmodule Spire.CombatStats do
  @moduledoc "Public combat-lifetime resource history, separate from current HP and turn counts."
  defstruct hp_lost: 0, rounds_started: 0, shuffles: 0
  def fields, do: [:hp_lost, :rounds_started, :shuffles]
  def unit(:hp_lost), do: :hp
  def unit(:rounds_started), do: :count
  def unit(:shuffles), do: :count

  def new(options \\ []) do
    stats = struct!(__MODULE__, options)

    unless Enum.all?(
             fields(),
             &(is_integer(Map.fetch!(stats, &1)) and Map.fetch!(stats, &1) >= 0)
           ),
           do: raise(ArgumentError, "combat history values must be nonnegative integers")

    stats
  end

  def get(state, actor) do
    _ = Spire.State.actor!(state, actor)
    Map.get(state.combat_stats, actor, %__MODULE__{})
  end

  @doc "Initializes an explicit combat checkpoint while preserving resource history."
  def put_round(state, actor, round) when is_integer(round) and round >= 0 do
    unless Spire.State.actor!(state, actor).role == :player,
      do: raise(ArgumentError, "combat rounds belong to a player")

    stats = %{get(state, actor) | rounds_started: round}
    %{state | combat_stats: Map.put(state.combat_stats, actor, stats)}
  end

  def record_window(state, events) do
    Enum.reduce(events, state, fn
      %{type: :turn_start_before_draw} = event, state ->
        if Spire.State.actor!(state, event.actor).role == :player do
          stats = get(state, event.actor)
          put_round(state, event.actor, stats.rounds_started + 1)
        else
          state
        end

      %{type: :hp_lost} = event, state ->
        stats = get(state, event.actor)
        stats = %{stats | hp_lost: stats.hp_lost + Spire.Quantity.evaluate(event.amount, state)}
        %{state | combat_stats: Map.put(state.combat_stats, event.actor, stats)}

      %{type: :draw_pile_shuffled} = event, state ->
        stats = get(state, event.actor)
        stats = %{stats | shuffles: stats.shuffles + 1}
        %{state | combat_stats: Map.put(state.combat_stats, event.actor, stats)}

      _, state ->
        state
    end)
  end

  def observe(state),
    do: Map.new(state.actors, fn {id, _} -> {id, Map.from_struct(get(state, id))} end)
end
