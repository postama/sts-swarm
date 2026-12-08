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
    case transition(state, effect, options, :preview) do
      {:chance, next, result, remaining} ->
        prefix = if result.drawn == 0, do: [], else: [%{result | amount: result.drawn}]
        blocked = Effect.mechanics(%{effect | amount: Quantity.literal(:count, remaining)})
        {:chance, next, prefix, blocked}

      {next, result} ->
        {next, [result]}
    end
  end

  def resolve(state, effect, options \\ []), do: transition(state, effect, options, :execute)

  defp transition(state, effect, options, mode) do
    count = Quantity.evaluate(effect.amount, state)
    available = if State.zones!(state, effect.target).draw_blocked, do: 0, else: count
    context = %{catalog: Keyword.get(options, :catalog), mode: mode}

    case draw(state, effect.target, available, [], 0, [], context) do
      {:chance, next, cards, reshuffles, callbacks, remaining} ->
        {:chance, next, result(effect.target, count, cards, reshuffles, callbacks), remaining}

      {next, cards, reshuffles, callbacks} ->
        {next, result(effect.target, count, cards, reshuffles, callbacks)}
    end
  end

  defp result(target, count, cards, reshuffles, callbacks) do
    result = %{
      op: :draw,
      target: target,
      amount: count,
      cards: cards,
      drawn: length(cards),
      reshuffles: reshuffles
    }

    if callbacks == [], do: result, else: Map.put(result, :callbacks, callbacks)
  end

  defp draw(state, _id, 0, cards, reshuffles, callbacks, _context),
    do: {state, Enum.reverse(cards), reshuffles, Enum.reverse(callbacks)}

  defp draw(state, id, count, cards, reshuffles, callbacks, context) do
    zones = State.zones!(state, id)

    case {zones, context.mode} do
      {%{draw: [], discard: []}, _} ->
        {state, Enum.reverse(cards), reshuffles, Enum.reverse(callbacks)}

      {%{known_top: []}, :preview} ->
        {:chance, state, Enum.reverse(cards), reshuffles, Enum.reverse(callbacks), count}

      {%{draw: [], discard: discard}, :execute} ->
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

        draw(state, id, count, cards, reshuffles + 1, callbacks, context)

      {_, _} ->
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
        {state, effects} = Spire.DrawCallback.resolve(state, id, card, context.catalog)

        callbacks =
          if effects == [], do: callbacks, else: [%{card: card, effects: effects} | callbacks]

        event = Event.new(:card_drawn, id, Quantity.literal(:count, 1), card)

        event =
          if context.catalog,
            do:
              Event.with_card_definition(event, Spire.Catalog.card!(context.catalog, state, card)),
            else: event

        state = Reactions.record(state, event)

        if ongoing and State.outcome(state) != :ongoing,
          do: {state, Enum.reverse([card | cards]), reshuffles, Enum.reverse(callbacks)},
          else: draw(state, id, count - 1, [card | cards], reshuffles, callbacks, context)
    end
  end
end
