defmodule Spire.Draw do
  @moduledoc false
  alias Spire.{Quantity, RNG, State}

  def uncertain?(state, effect) do
    zones = State.zones!(state, effect.target)

    not zones.draw_blocked and Quantity.evaluate(effect.amount, state) > 0 and
      (zones.draw != [] or zones.discard != [])
  end

  def resolve(state, effect) do
    zones = State.zones!(state, effect.target)
    count = Quantity.evaluate(effect.amount, state)

    {zones, rng, cards, reshuffles} =
      if zones.draw_blocked do
        {zones, state.rng, [], 0}
      else
        draw(zones, state.rng, count, [], 0)
      end

    state = State.put_zones(%{state | rng: rng}, effect.target, zones)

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

  defp draw(zones, rng, 0, cards, reshuffles),
    do: {zones, rng, Enum.reverse(cards), reshuffles}

  defp draw(%{draw: [], discard: []} = zones, rng, _count, cards, reshuffles),
    do: {zones, rng, Enum.reverse(cards), reshuffles}

  defp draw(%{draw: [], discard: discard} = zones, rng, count, cards, reshuffles) do
    {pile, rng} = RNG.shuffle(rng, discard)
    draw(%{zones | draw: pile, discard: []}, rng, count, cards, reshuffles + 1)
  end

  defp draw(zones, rng, count, cards, reshuffles) do
    {card, pile} = List.pop_at(zones.draw, -1)
    zones = %{zones | draw: pile, hand: zones.hand ++ [card]}
    draw(zones, rng, count - 1, [card | cards], reshuffles)
  end
end
