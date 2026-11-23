defmodule Spire.Draw do
  @moduledoc false
  alias Spire.{Effect, Event, Quantity, Reactions, RNG, State}

  def uncertain?(state, effect) do
    zones = State.zones!(state, effect.target)

    known = length(zones.known_top)

    not zones.draw_blocked and Quantity.evaluate(effect.amount, state) > known and
      length(zones.draw) + length(zones.discard) > known
  end

  def preview_transition(state, effect, options \\ []) do
    if uncertain?(state, effect) do
      count = Quantity.evaluate(effect.amount, state)
      known = length(State.zones!(state, effect.target).known_top)

      if known == 0 do
        {:chance, state, [], Effect.mechanics(effect)}
      else
        {next, result} =
          resolve(state, %{effect | amount: Quantity.literal(:count, known)}, options)

        remaining = %{effect | amount: Quantity.literal(:count, count - known)}

        if State.outcome(state) == :ongoing and State.outcome(next) != :ongoing,
          do: {next, [%{result | amount: count}]},
          else: {:chance, next, [result], Effect.mechanics(remaining)}
      end
    else
      {next, result} = resolve(state, effect, options)
      {next, [result]}
    end
  end

  def resolve(state, effect, options \\ []) do
    count = Quantity.evaluate(effect.amount, state)

    {state, cards, reshuffles, callbacks} =
      if State.zones!(state, effect.target).draw_blocked,
        do: {state, [], 0, []},
        else: draw(state, effect.target, count, [], 0, [], Keyword.get(options, :catalog))

    result =
      %{
        op: :draw,
        target: effect.target,
        amount: count,
        cards: cards,
        drawn: length(cards),
        reshuffles: reshuffles
      }

    {state, if(callbacks == [], do: result, else: Map.put(result, :callbacks, callbacks))}
  end

  defp draw(state, _id, 0, cards, reshuffles, callbacks, _catalog),
    do: {state, Enum.reverse(cards), reshuffles, Enum.reverse(callbacks)}

  defp draw(state, id, count, cards, reshuffles, callbacks, catalog) do
    zones = State.zones!(state, id)

    case {zones.draw, zones.discard} do
      {[], []} ->
        {state, Enum.reverse(cards), reshuffles, Enum.reverse(callbacks)}

      {[], discard} ->
        {pile, rng} = RNG.shuffle(state.rng, discard)

        state =
          State.put_zones(%{state | rng: rng}, id, %{
            zones
            | draw: pile,
              discard: [],
              known_draw: Enum.sort(discard),
              known_top: []
          })

        state =
          Reactions.record(state, Event.new(:draw_pile_shuffled, id, Quantity.literal(:count, 1)))

        draw(state, id, count, cards, reshuffles + 1, callbacks, catalog)

      {_draw, _discard} ->
        {card, pile} = List.pop_at(zones.draw, -1)

        state =
          State.put_zones(state, id, %{
            zones
            | draw: pile,
              hand: zones.hand ++ [card],
              known_draw: List.delete(zones.known_draw, card),
              known_top: Enum.drop(zones.known_top, 1)
          })

        ongoing = State.outcome(state) == :ongoing
        {state, effects} = Spire.DrawCallback.resolve(state, id, card, catalog)

        callbacks =
          if effects == [], do: callbacks, else: [%{card: card, effects: effects} | callbacks]

        event = Event.new(:card_drawn, id, Quantity.literal(:count, 1), card)

        event =
          if catalog,
            do: Event.with_card_definition(event, Spire.Catalog.card!(catalog, state, card)),
            else: event

        state = Reactions.record(state, event)

        if ongoing and State.outcome(state) != :ongoing,
          do: {state, Enum.reverse([card | cards]), reshuffles, Enum.reverse(callbacks)},
          else: draw(state, id, count - 1, [card | cards], reshuffles, callbacks, catalog)
    end
  end
end
