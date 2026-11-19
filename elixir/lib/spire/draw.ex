defmodule Spire.Draw do
  @moduledoc false
  alias Spire.{Event, Quantity, Reactions, RNG, State}

  def uncertain?(state, effect) do
    zones = State.zones!(state, effect.target)

    not zones.draw_blocked and Quantity.evaluate(effect.amount, state) > 0 and
      (zones.draw != [] or zones.discard != [])
  end

  def resolve(state, effect) do
    count = Quantity.evaluate(effect.amount, state)

    {state, cards, reshuffles} =
      if State.zones!(state, effect.target).draw_blocked,
        do: {state, [], 0},
        else: draw(state, effect.target, count, [], 0)

    {state,
     %{
       op: :draw,
       target: effect.target,
       amount: count,
       cards: cards,
       drawn: length(cards),
       reshuffles: reshuffles
     }}
  end

  defp draw(state, _id, 0, cards, reshuffles),
    do: {state, Enum.reverse(cards), reshuffles}

  defp draw(state, id, count, cards, reshuffles) do
    zones = State.zones!(state, id)

    case {zones.draw, zones.discard} do
      {[], []} ->
        {state, Enum.reverse(cards), reshuffles}

      {[], discard} ->
        {pile, rng} = RNG.shuffle(state.rng, discard)
        state = State.put_zones(%{state | rng: rng}, id, %{zones | draw: pile, discard: []})

        state =
          Reactions.record(state, Event.new(:draw_pile_shuffled, id, Quantity.literal(:count, 1)))

        draw(state, id, count, cards, reshuffles + 1)

      {_draw, _discard} ->
        {card, pile} = List.pop_at(zones.draw, -1)
        state = State.put_zones(state, id, %{zones | draw: pile, hand: zones.hand ++ [card]})

        state =
          Reactions.record(state, Event.new(:card_drawn, id, Quantity.literal(:count, 1), card))

        draw(state, id, count - 1, [card | cards], reshuffles)
    end
  end
end
