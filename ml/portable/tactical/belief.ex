defmodule SpireML.Tactical.Belief do
  @moduledoc """
  Root samples for solo combat with a publicly supplied physical deck.

  Draw membership is inferred from the starting deck and the visible zones.
  The public top prefix survives sampling. Each simulation gets a new gameplay
  RNG, independent of the real combat's RNG and the search's action RNG.
  """

  alias Spire.{ChooseCards, ModelObservation, Potion, RNG, State}

  @outside_draw [:hand, :discard, :exhaust, :supply, :playing, :scry, :attached, :powers]

  def prepare(combat, observation, deck, options \\ []) do
    {view, top, hidden} = draw_membership(observation, deck)

    unless length(hidden) + length(top) == view.draw_count do
      raise ArgumentError, "public deck does not account for the draw pile"
    end

    %{
      top: top,
      hidden: hidden,
      discard_top: view.discard_top,
      discard: references(view.discard),
      potions: potion_belief(combat, observation, options)
    }
  end

  def accounted?(observation, deck) do
    {view, top, hidden} = draw_membership(observation, deck)
    length(hidden) + length(top) == view.draw_count
  end

  defp draw_membership(observation, deck) do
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

    {view, top, hidden}
  end

  defp potion_belief(combat, observation, options) do
    count = observation.state.potion_deck_count

    case Keyword.fetch(options, :potion_pool) do
      {:ok, pool} ->
        owned = get_in(observation.state, [:potions, observation.player, :items, :items]) || []
        offers = get_in(observation.state, [:potion_offers, observation.player, :items]) || []

        available =
          Enum.reduce(owned ++ offers, pool, fn mechanics, potions ->
            case Enum.find_index(potions, fn potion ->
                   ModelObservation.mechanics(Potion.mechanics(potion)) == mechanics
                 end) do
              nil -> potions
              index -> List.delete_at(potions, index)
            end
          end)

        if count > length(available), do: raise(ArgumentError, "potion belief pool is too small")
        {available, count}

      :error when count == 0 ->
        # Keep nil for combats without a physical reward deck.
        if combat.state.potion_deck == [], do: {[], 0}

      :error ->
        raise ArgumentError, "search requires a belief for concealed potions"
    end
  end

  def sample(combat, belief, rng) do
    {tail, rng} = RNG.shuffle(rng, belief.hidden)
    {discard, rng} = RNG.shuffle(rng, Enum.sort(List.delete(belief.discard, belief.discard_top)))
    discard = discard ++ List.wrap(belief.discard_top)
    {potion_deck, rng} = sample_potions(belief.potions, rng)
    {seed, rng} = RNG.next53(rng)
    zones = State.zones!(combat.state, combat.player)
    zones = %{zones | draw: tail ++ Enum.reverse(belief.top), discard: discard}

    state =
      State.put_zones(
        %{combat.state | rng: RNG.new(seed), potion_deck: potion_deck},
        combat.player,
        zones
      )
      |> reorder_discard_choice(combat.player, discard)

    {%{combat | state: state}, rng}
  end

  defp reorder_discard_choice(
         %{pending_choice: %{spec: %ChooseCards{owner: player, zone: :discard}} = choice} = state,
         player,
         discard
       ) do
    # The engine validates candidates in source order. Their membership is public.
    candidates = MapSet.new(choice.candidates)
    %{state | pending_choice: %{choice | candidates: Enum.filter(discard, &(&1 in candidates))}}
  end

  defp reorder_discard_choice(state, _player, _discard), do: state

  defp sample_potions(nil, rng), do: {nil, rng}
  defp sample_potions({_, 0}, rng), do: {[], rng}

  defp sample_potions({pool, count}, rng) do
    {sample, rng} = RNG.shuffle(rng, pool)
    {Enum.take(sample, count), rng}
  end

  defp references(%{items: %MapSet{} = items}), do: Enum.to_list(items)
  defp references(%{items: items}) when is_map(items), do: Map.keys(items)
  defp references(%{items: items}), do: items
end
