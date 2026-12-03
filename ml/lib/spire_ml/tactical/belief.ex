defmodule SpireML.Tactical.Belief do
  @moduledoc """
  Root samples for solo combat with a publicly supplied physical deck.

  Draw membership is inferred from the starting deck and the visible zones.
  The public top prefix survives sampling. Each simulation gets a new gameplay
  RNG, independent of the real combat's RNG and the search's action RNG.
  """

  alias Spire.{RNG, State}

  @outside_draw [:hand, :discard, :exhaust, :supply, :playing, :scry, :attached, :powers]

  def prepare(combat, observation, deck) do
    if combat.state.potion_deck not in [nil, []] do
      raise ArgumentError, "search requires a belief for concealed potions"
    end

    view = observation.state.zones[observation.player]
    visible_elsewhere = MapSet.new(Enum.flat_map(@outside_draw, &references(view[&1])))
    top = view.known_top.items

    hidden =
      deck
      |> MapSet.new()
      |> MapSet.union(view.known_draw.items)
      |> MapSet.difference(visible_elsewhere)
      |> MapSet.difference(MapSet.new(top))
      |> Enum.sort()

    unless length(hidden) + length(top) == view.draw_count do
      raise ArgumentError, "public deck does not account for the draw pile"
    end

    %{top: top, hidden: hidden, discard_top: view.discard_top, discard: references(view.discard)}
  end

  def sample(combat, belief, rng) do
    {tail, rng} = RNG.shuffle(rng, belief.hidden)
    {discard, rng} = RNG.shuffle(rng, Enum.sort(List.delete(belief.discard, belief.discard_top)))
    discard = discard ++ List.wrap(belief.discard_top)
    {seed, rng} = RNG.next53(rng)
    zones = State.zones!(combat.state, combat.player)
    zones = %{zones | draw: tail ++ Enum.reverse(belief.top), discard: discard}
    state = State.put_zones(%{combat.state | rng: RNG.new(seed)}, combat.player, zones)
    {%{combat | state: state}, rng}
  end

  defp references(%{items: %MapSet{} = items}), do: Enum.to_list(items)
  defp references(%{items: items}) when is_map(items), do: Map.keys(items)
  defp references(%{items: items}), do: items
end
