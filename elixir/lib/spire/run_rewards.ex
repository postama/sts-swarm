defmodule Spire.RunRewards do
  @moduledoc "Room rewards can be revealed independently before any choices are finalized."

  alias Spire.{Effect, PotionInventory, Power, Quantity, RunItemEffect, RunItems}

  defstruct hidden: %{}, revealed: %{}

  def encounter(items, room, region, modifiers \\ []) do
    gold = if items.encounter_gold > 0, do: [{:gold, items.encounter_gold}], else: []
    printed = Enum.map(items.encounter_items, &{&1, 1})

    extra =
      case {room, region} do
        {:boss, region} when region in [:exordium, :city] -> [boss: 1, rare: 3]
        {room, _} when room in [:combat, :elite] -> card_reward(room, region, modifiers)
        _ -> []
      end

    {%{items | encounter_gold: 0, encounter_items: []}, new(gold ++ printed ++ extra)}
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

  def empty?(rewards), do: map_size(rewards.hidden) == 0 and map_size(rewards.revealed) == 0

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

    unseen ++ in_hand
  end

  defp reveals(kind, items, modifiers, character) do
    if kind in [:normal, :upgraded_normal, :rare] and :prismatic_shard in modifiers do
      source_kind = if kind == :upgraded_normal, do: :normal, else: kind
      Enum.map(RunItems.mixed_sources(items, source_kind, character), &{:reveal_reward, kind, &1})
    else
      [{:reveal_reward, kind}]
    end
  end

  def observe(rewards) do
    %{
      unrevealed: Enum.sort(Map.keys(rewards.hidden)),
      gold: Quantity.mechanics(Quantity.literal(:gold, Map.get(rewards.hidden, :gold, 0))),
      revealed:
        Map.new(rewards.revealed, fn
          {:potion, potion} -> {:potion, Spire.Potion.mechanics(potion)}
          {kind, offer} -> {kind, RunItems.observe_offer(offer)}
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
    inventory = PotionInventory.get(items.state, items.owner)

    available =
      length(inventory.items) < inventory.limit and
        not Power.blocks_gain?(items.state, items.owner, :potions)

    claim = if available, do: [{:claim_reward, :potion, :take}], else: []

    discards =
      if length(inventory.items) >= inventory.limit and
           not Power.blocks_gain?(items.state, items.owner, :potions) do
        for {_, index} <- Enum.with_index(inventory.items), do: {:discard_for_reward, index}
      else
        []
      end

    claim ++ discards ++ [{:skip_reward, :potion}]
  end

  defp revealed_actions(kind, offer, items) do
    %{items | pending: offer}
    |> RunItems.legal_actions()
    |> Enum.map(fn
      :skip_run_reward -> {:skip_reward, kind}
      {:choose_run_cards, []} -> {:skip_reward, kind}
      action -> {:claim_reward, kind, action}
    end)
  end

  defp settle(rewards, items, :potion, action) do
    {potion, revealed} = Map.pop!(rewards.revealed, :potion)

    state =
      case action do
        :take ->
          {:ok, state} = PotionInventory.gain(items.state, items.owner, potion)
          state

        :skip_run_reward ->
          PotionInventory.return_to_deck(items.state, potion)
      end

    {%{rewards | revealed: revealed}, %{items | state: state}}
  end

  defp settle(rewards, items, kind, action) do
    {offer, revealed} = Map.pop!(rewards.revealed, kind)

    action =
      if kind in [:upgrade, :transform] and action == :skip_run_reward,
        do: {:choose_run_cards, []},
        else: action

    {%{rewards | revealed: revealed}, RunItems.step(%{items | pending: offer}, action)}
  end
end
