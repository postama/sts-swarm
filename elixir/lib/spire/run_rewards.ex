defmodule Spire.RunRewards do
  @moduledoc "Room rewards can be revealed independently before any choices are finalized."

  alias Spire.{Catalog, Effect, PotionInventory, Power, Quantity, RunItemEffect, RunItems}

  defstruct hidden: %{}, revealed: %{}, bonus_potions: []

  def encounter(items, room, region, modifiers \\ []) do
    gold = if items.encounter_gold > 0, do: [{:gold, items.encounter_gold}], else: []
    printed = Enum.map(items.encounter_items, &{&1, 1})

    extra =
      case {room, region} do
        {:boss, region} when region in [:exordium, :city] -> [boss: 1, rare: 3]
        {room, _} when room in [:combat, :elite] -> card_reward(room, region, modifiers)
        _ -> []
      end

    {items, bonus} = take_encounter(items)
    {items, %{new(gold ++ printed ++ extra) | bonus_potions: bonus}}
  end

  def discard_encounter(items, bonus_potions) do
    {items, potions} = take_encounter(items)

    state =
      Enum.reduce(bonus_potions ++ potions, items.state, &PotionInventory.return_to_deck(&2, &1))

    %{items | state: state}
  end

  defp take_encounter(items) do
    bonus = PotionInventory.offers(items.state, items.owner)
    state = %{items.state | potion_offers: Map.delete(items.state.potion_offers, items.owner)}
    {%{items | state: state, encounter_gold: 0, encounter_items: []}, bonus}
  end

  defp card_reward(room, region, modifiers) do
    cond do
      :transformed in modifiers -> [transform: 1]
      :vintage in modifiers and room == :combat -> [relic: 1]
      room == :elite and region != :exordium -> [upgraded_normal: 1]
      true -> [normal: 1]
    end
  end

  def new(rewards), do: %__MODULE__{hidden: Map.new(rewards)}

  def empty?(rewards),
    do:
      map_size(rewards.hidden) == 0 and map_size(rewards.revealed) == 0 and
        rewards.bonus_potions == []

  def available?(rewards, kind),
    do: Map.has_key?(rewards.hidden, kind) or Map.has_key?(rewards.revealed, kind)

  def legal_actions(rewards, items, modifiers \\ [], character \\ nil) do
    in_hand =
      rewards.revealed
      |> Enum.sort()
      |> Enum.flat_map(fn {kind, offer} -> revealed_actions(kind, offer, items) end)

    unseen =
      rewards.hidden
      |> Enum.sort()
      |> Enum.flat_map(fn
        {:gold, _} -> [{:claim_reward, :gold}, {:skip_reward, :gold}]
        {kind, _} -> reveals(kind, items, modifiers, character) ++ [{:skip_reward, kind}]
      end)

    Enum.uniq(unseen ++ in_hand ++ bonus_potion_actions(rewards.bonus_potions, items))
  end

  defp reveals(kind, items, modifiers, character) do
    if kind in [:normal, :upgraded_normal, :rare] and :prismatic_shard in modifiers do
      source_kind = if kind == :upgraded_normal, do: :normal, else: kind
      Enum.map(RunItems.mixed_sources(items, source_kind, character), &{:reveal_reward, kind, &1})
    else
      [{:reveal_reward, kind}]
    end
  end

  def observe(rewards, items \\ nil) do
    %{
      unrevealed: Enum.sort(Map.keys(rewards.hidden)),
      bonus_potions: Enum.map(rewards.bonus_potions, &Spire.Potion.mechanics/1),
      gold: Quantity.mechanics(Quantity.literal(:gold, Map.get(rewards.hidden, :gold, 0))),
      revealed:
        Map.new(rewards.revealed, fn
          {:potion, potion} -> {:potion, Spire.Potion.mechanics(potion)}
          {kind, offer} -> {kind, RunItems.observe_offer(available_offer(offer, items), items)}
        end)
    }
  end

  def step(rewards, items, {:reveal_reward, kind}) do
    {amount, hidden} = Map.pop!(rewards.hidden, kind)
    rewards = %{rewards | hidden: hidden}

    put_reveal(rewards, kind, reveal(items, kind, amount))
  end

  def step(rewards, items, {:reveal_reward, kind, character, sources}) do
    source_kind = if kind == :upgraded_normal, do: :normal, else: kind
    items = RunItems.open_mixed_offer(items, source_kind, character, sources)
    rewards = %{rewards | hidden: Map.delete(rewards.hidden, kind)}
    put_reveal(rewards, kind, {%{items | pending: nil}, items.pending})
  end

  def step(rewards, items, {:claim_reward, :gold}) do
    {amount, hidden} = Map.pop!(rewards.hidden, :gold)
    effect = Effect.gain_gold(items.owner, Quantity.literal(:gold, amount))
    {%{rewards | hidden: hidden}, RunItems.resolve_effects(items, [effect])}
  end

  def step(rewards, items, {:claim_reward, kind, action}),
    do: settle(rewards, items, kind, action)

  def step(rewards, items, {:skip_reward, kind}) do
    if Map.has_key?(rewards.revealed, kind),
      do: settle(rewards, items, kind, :skip_run_reward),
      else: {%{rewards | hidden: Map.delete(rewards.hidden, kind)}, items}
  end

  def step(rewards, items, {action, index})
      when action in [:claim_bonus_potion, :skip_bonus_potion] do
    {potion, bonus} = List.pop_at(rewards.bonus_potions, index)
    choice = if action == :claim_bonus_potion, do: :take, else: :skip_run_reward
    {%{rewards | bonus_potions: bonus}, settle_potion(items, potion, choice)}
  end

  defp put_reveal(rewards, _kind, {items, nil}), do: {rewards, items}

  defp put_reveal(rewards, :upgraded_normal, {items, offer}),
    do:
      {%{
         rewards
         | revealed: Map.put(rewards.revealed, :upgraded_normal, Map.put(offer, :upgraded, true))
       }, items}

  defp put_reveal(rewards, kind, {items, offer}),
    do: {%{rewards | revealed: Map.put(rewards.revealed, kind, offer)}, items}

  defp reveal(items, :potion, _amount) do
    {potion, state} = PotionInventory.reveal_for_purchase(items.state)
    {%{items | state: state}, potion}
  end

  defp reveal(items, kind, amount) do
    op =
      case kind do
        :normal -> :normal_packs
        :upgraded_normal -> :normal_packs
        :rare -> :rare_offer
        :relic -> :relic_offer
        :boss -> :boss_offer
        :upgrade -> :upgrade_cards
        :transform -> :transform_cards
      end

    run =
      RunItems.resolve_effects(items, [RunItemEffect.new(op, Quantity.literal(:count, amount))])

    {%{run | pending: nil}, run.pending}
  end

  defp revealed_actions(:potion, _offer, items) do
    status = potion_status(items)
    claim = if status == :available, do: [{:claim_reward, :potion, :take}], else: []
    claim ++ potion_discards(items, status) ++ [{:skip_reward, :potion}]
  end

  defp revealed_actions(kind, offer, items) do
    %{items | pending: available_offer(offer, items)}
    |> RunItems.legal_actions()
    |> Enum.map(fn
      :skip_run_reward -> {:skip_reward, kind}
      {:choose_run_cards, []} -> {:skip_reward, kind}
      action -> {:claim_reward, kind, action}
    end)
  end

  defp bonus_potion_actions([], _items), do: []

  defp bonus_potion_actions(potions, items) do
    status = potion_status(items)
    skips = Enum.with_index(potions, fn _, index -> {:skip_bonus_potion, index} end)

    claims =
      if status == :available,
        do: Enum.with_index(potions, fn _, index -> {:claim_bonus_potion, index} end),
        else: []

    claims ++ potion_discards(items, status) ++ skips
  end

  defp potion_status(items) do
    inventory = PotionInventory.get(items.state, items.owner)

    cond do
      Power.blocks_gain?(items.state, items.owner, :potions) -> :blocked
      length(inventory.items) < inventory.limit -> :available
      true -> :full
    end
  end

  defp potion_discards(items, :full) do
    inventory = PotionInventory.get(items.state, items.owner)
    Enum.with_index(inventory.items, fn _, index -> {:discard_for_reward, index} end)
  end

  defp potion_discards(_items, _status), do: []

  defp settle(rewards, items, :potion, action) do
    {potion, revealed} = Map.pop!(rewards.revealed, :potion)
    {%{rewards | revealed: revealed}, settle_potion(items, potion, action)}
  end

  defp settle(rewards, items, kind, action) do
    {offer, revealed} = Map.pop!(rewards.revealed, kind)
    offer = available_offer(offer, items)

    action =
      if kind in [:upgrade, :transform] and action == :skip_run_reward,
        do: {:choose_run_cards, []},
        else: action

    {%{rewards | revealed: revealed}, RunItems.step(%{items | pending: offer}, action)}
  end

  defp available_offer(%{kind: :cards, op: op} = offer, items) when not is_nil(items) do
    candidates =
      case op do
        :transform_cards ->
          if RunItems.transform_capacity(items) > 0,
            do: Enum.filter(items.deck, &RunItems.transformable?(items, &1)),
            else: []

        :upgrade_cards ->
          Enum.filter(items.deck, &Catalog.card!(items.catalog, items.state, &1).upgrade)
      end

    %{offer | candidates: candidates, maximum: min(offer.maximum, length(candidates))}
  end

  defp available_offer(offer, _items), do: offer

  defp settle_potion(items, potion, :take) do
    {:ok, state} = PotionInventory.gain(items.state, items.owner, potion)
    %{items | state: state}
  end

  defp settle_potion(items, potion, :skip_run_reward),
    do: %{items | state: PotionInventory.return_to_deck(items.state, potion)}
end
