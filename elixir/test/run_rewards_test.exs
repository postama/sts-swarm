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
end
