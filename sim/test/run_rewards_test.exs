defmodule Spire.RunRewardsTest do
  use ExUnit.Case, async: true

  alias Spire.{Actor, Catalog, RunItems, RunRewards, State}
  alias Spire.Content.BoardGame.{Cards, Potions, Relics}

  test "independently reveal and inspect combat rewards before committing a choice" do
    card = Cards.fetch!("BGAnger")
    rare = Cards.fetch!("BGFeed")
    potion = hd(Potions.shuffled_deck(9))
    relic = Relics.fetch!("BGRegal Pillow")
    state = State.new(%{"p" => Actor.new(:player, 12, 12)})
    state = Spire.PotionInventory.put_deck(state, [potion])

    items =
      RunItems.new(state, "p", Catalog.new([], %{}), [],
        decks: %{normal: [:golden_ticket, card], rare: [rare], relic: [relic]},
        encounter_gold: 2,
        encounter_items: [:potion, :relic]
      )

    {items, rewards} = RunRewards.encounter(items, :elite, :exordium)
    assert RunRewards.observe(rewards).revealed == %{}
    {rewards, items} = RunRewards.step(rewards, items, {:reveal_reward, :normal})
    {rewards, items} = RunRewards.step(rewards, items, {:reveal_reward, :potion})
    {rewards, items} = RunRewards.step(rewards, items, {:reveal_reward, :relic})

    assert Map.keys(RunRewards.observe(rewards).revealed) |> Enum.sort() == [
             :normal,
             :potion,
             :relic
           ]

    {rewards, items} = RunRewards.step(rewards, items, {:claim_reward, :gold})
    {rewards, items} = RunRewards.step(rewards, items, {:skip_reward, :potion})
    {rewards, items} = RunRewards.step(rewards, items, {:skip_reward, :relic})

    {rewards, items} =
      RunRewards.step(rewards, items, {:claim_reward, :normal, {:claim_run_reward, 0}})

    assert RunRewards.empty?(rewards)
    assert State.actor!(items.state, "p").gold == 2
    assert items.state.potion_deck == [potion]
    assert items.decks.relic == [relic]
    assert items.decks.normal == [:golden_ticket, card]
    assert items.decks.rare == []
    assert [copy] = items.deck
    assert Catalog.card!(items.catalog, items.state, copy) == rare
  end

  test "later elite rewards show and grant an upgrade without changing the unclaimed copy" do
    card = Cards.fetch!("BGAnger")
    state = State.new(%{"p" => Actor.new(:player, 12, 12)})
    items = RunItems.new(state, "p", Catalog.new([], %{}), [], decks: %{normal: [card, card]})

    {items, rewards} = RunRewards.encounter(items, :elite, :city)
    {rewards, items} = RunRewards.step(rewards, items, {:reveal_reward, :upgraded_normal})

    {rewards, items} =
      RunRewards.step(rewards, items, {:claim_reward, :upgraded_normal, {:claim_run_reward, 1}})

    assert RunRewards.empty?(rewards)
    assert items.decks.normal == [card]
    assert [copy] = items.deck
    assert Catalog.card!(items.catalog, items.state, copy) == card.upgrade
  end

  test "reward choice candidates stay valid after another upgrade resolves" do
    card = Cards.fetch!("BGAnger")
    state = State.new(%{"p" => Actor.new(:player, 12, 12)})
    catalog = Catalog.new([card, card.upgrade], %{"a" => card.key})
    items = RunItems.new(state, "p", catalog, ["a"])
    rewards = RunRewards.new(upgrade: 1)

    {rewards, items} = RunRewards.step(rewards, items, {:reveal_reward, :upgrade})

    assert {:claim_reward, :upgrade, {:choose_run_cards, ["a"]}} in RunRewards.legal_actions(
             rewards,
             items
           )

    upgraded = RunItems.smith(items, "a")
    assert RunRewards.legal_actions(rewards, upgraded) == [{:skip_reward, :upgrade}]
  end

  test "a revealed relic that is already owned can still be returned to its physical deck" do
    pillow = Relics.fetch!("BGRegal Pillow")
    state = State.new(%{"p" => Actor.new(:player, 12, 12)})
    items = RunItems.new(state, "p", Catalog.new([], %{}), [], decks: %{relic: [pillow]})
    rewards = RunRewards.new(relic: 1)
    {rewards, items} = RunRewards.step(rewards, items, {:reveal_reward, :relic})

    assert {:claim_reward, :relic, {:claim_run_reward, 0}} in RunRewards.legal_actions(
             rewards,
             items
           )

    items = RunItems.equip(items, pillow)
    assert RunRewards.legal_actions(rewards, items) == [{:skip_reward, :relic}]

    {rewards, items} = RunRewards.step(rewards, items, {:skip_reward, :relic})
    assert RunRewards.empty?(rewards)
    assert items.decks.relic == [pillow]
    assert RunItems.owned_relics(items) == [pillow]

    effect = Spire.RunItemEffect.new(:relic_offer, Spire.Quantity.literal(:count, 1), minimum: 1)
    pending = RunItems.resolve_effects(items, [effect])
    assert RunItems.legal_actions(pending) == [:skip_run_reward]
    assert RunItems.step(pending, :skip_run_reward) == items
  end

  test "a charged Egg previews the same card the reward grants without spending a charge" do
    card = Cards.fetch!("BGAnger")
    egg = Relics.fetch!("BGMolten Egg 2")
    state = State.new(%{"p" => Actor.new(:player, 12, 12)})
    items = RunItems.new(state, "p", Catalog.new([], %{}), [], decks: %{normal: [card]})
    items = RunItems.equip(items, egg)

    {rewards, items} =
      RunRewards.step(RunRewards.new(normal: 1), items, {:reveal_reward, :normal})

    assert RunRewards.observe(rewards, items).revealed.normal.cards == [
             Spire.Card.mechanics(card.upgrade)
           ]

    charge = items.relics[egg.key].charges

    {_, acquired} =
      RunRewards.step(rewards, items, {:claim_reward, :normal, {:claim_run_reward, 0}})

    assert items.relics[egg.key].charges == charge
    assert acquired.relics[egg.key].charges == charge - 1
  end
end
