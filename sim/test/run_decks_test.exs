defmodule Spire.RunDecksTest do
  use ExUnit.Case, async: true

  alias Spire.{Actor, Catalog, Codec, Quantity, RunDecks, RunItemEffect, RunItems, State}

  test "seeded physical decks preserve copies and separate every character's rarities" do
    for character <- [:ironclad, :silent, :defect, :watcher] do
      {decks, potions} = RunDecks.deal(character, 7, colorless_unlocked: true)
      assert RunDecks.deal(character, 7, colorless_unlocked: true) == {decks, potions}
      assert Enum.count(decks.normal, &(&1 == :golden_ticket)) == 2
      assert Enum.count(decks.curse, &(&1.key == "BGInjury")) == 2
      assert length(decks.curse) == 13
      assert length(decks.colorless) == 22
      assert Enum.all?(decks.rare, &(&1.character == character))
      assert length(decks.boss) == 20
      assert length(potions) == 29
    end
  end

  test "boss and colorless offers return only unclaimed physical copies" do
    {decks, _potions} = RunDecks.deal(:ironclad, 7, colorless_unlocked: true)
    state = State.new(%{"solo" => Actor.new(:player, 12, 12)})
    run = RunItems.new(state, "solo", Catalog.new([], %{}), [], decks: decks)

    boss =
      RunItems.resolve_effects(run, [RunItemEffect.new(:boss_offer, Quantity.literal(:count, 1))])

    assert length(boss.pending.cards) == 3
    assert Codec.decode_run_items(Codec.encode_run_items(boss)) == boss
    skipped = RunItems.step(boss, :skip_run_reward)
    assert skipped.decks.boss == Enum.drop(decks.boss, 3) ++ Enum.take(decks.boss, 3)

    colorless =
      RunItems.resolve_effects(skipped, [
        RunItemEffect.new(:colorless_offer, Quantity.literal(:count, 3))
      ])

    taken = RunItems.step(colorless, {:claim_run_reward, 1})
    assert length(taken.deck) == 1

    assert taken.decks.colorless ==
             (Enum.drop(decks.colorless, 3) ++ Enum.take(decks.colorless, 3))
             |> List.delete(Enum.at(decks.colorless, 1))
  end
end
