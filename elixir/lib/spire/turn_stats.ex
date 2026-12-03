defmodule Spire.TurnStats do
  @moduledoc "Public per-actor count resources derived from completed lifecycle facts."
  @fields [
    :cards_played,
    :attacks_played,
    :skills_played,
    :powers_played,
    :manual_discards,
    :discard_actions,
    :cards_exhausted,
    :cards_drawn,
    :hits_dealt,
    :stance_changes,
    :leftover_block
  ]
  @events %{
    card_played: :cards_played,
    attack_played: :attacks_played,
    skill_played: :skills_played,
    power_played: :powers_played,
    manual_card_discarded: :manual_discards,
    discard_action: :discard_actions,
    card_exhausted: :cards_exhausted,
    card_drawn: :cards_drawn,
    hit_dealt: :hits_dealt,
    stance_changed: :stance_changes
  }
  defstruct cards_played: 0,
            attacks_played: 0,
            skills_played: 0,
            powers_played: 0,
            manual_discards: 0,
            discard_actions: 0,
            cards_exhausted: 0,
            cards_drawn: 0,
            hits_dealt: 0,
            stance_changes: 0,
            leftover_block: 0

  def fields, do: @fields

  @doc "Records leftover Block cleared at the start of the actor's turn."
  def put_leftover_block(state, actor, amount) when is_integer(amount) and amount >= 0 do
    stats = %{get(state, actor) | leftover_block: amount}
    %{state | turn_stats: Map.put(state.turn_stats, actor, stats)}
  end

  def new(options \\ []) do
    stats = struct!(__MODULE__, options)

    unless Enum.all?(
             @fields,
             &(is_integer(Map.fetch!(stats, &1)) and Map.fetch!(stats, &1) >= 0)
           ),
           do: raise(ArgumentError, "turn counters must be nonnegative integers")

    stats
  end

  def get(state, actor) do
    _ = Spire.State.actor!(state, actor)
    Map.get(state.turn_stats, actor, %__MODULE__{})
  end

  def record_window(state, events) do
    Enum.reduce(events, state, fn event, state ->
      case Map.get(@events, event.type) do
        nil ->
          state

        field ->
          amount =
            if event.amount.unit == :count,
              do: Spire.Quantity.evaluate(event.amount, state),
              else: 1

          stats = get(state, event.actor) |> Map.update!(field, &(&1 + amount))
          %{state | turn_stats: Map.put(state.turn_stats, event.actor, stats)}
      end
    end)
  end

  def observe(state),
    do: Map.new(state.actors, fn {id, _} -> {id, Map.from_struct(get(state, id))} end)
end
