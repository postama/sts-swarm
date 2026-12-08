defmodule Spire.BattleHymnTest do
  use ExUnit.Case, async: true

  alias Spire.{
    Action,
    ActivePower,
    Actor,
    CardPlay,
    Catalog,
    Choices,
    Codec,
    Reactions,
    State,
    Zones
  }

  alias Spire.Content.BoardGame.{Cards, Powers}

  test "actual card and 96 activation decisions cover stances, tokens, enemy Block, and fallback" do
    assert Spire.CatalogFixture.verify(Cards.BattleHymn, "battle_hymn_card") == 16
    assert Spire.ActivePowerFixture.verify(Powers.BattleHymn.definition(), "battle_hymn") == 96
    assert Powers.fetch!("BGBattleHymnPower") == Powers.BattleHymn.definition()
    for card <- Cards.BattleHymn.definitions(), do: assert(Cards.fetch!(card.key) == card)
  end

  test "physical copies combine, Wrath adds one scaled bonus, and hit tokens remain untouched" do
    catalog =
      Catalog.new(Cards.definitions(), %{"base" => "BGBattleHymn", "up" => "BGBattleHymn+"})

    initial =
      State.new(%{
        "p" => Actor.new(:player, 10, 10, energy: 3, strength: 8, weak: 1),
        "e" => Actor.new(:enemy, 100, 100, vulnerable: 1),
        "other" => Actor.new(:enemy, 100, 100)
      })
      |> State.put_zones("p", Zones.new(hand: ["base", "up"]))

    {one, _} = CardPlay.play(initial, catalog, "p", Action.play_card("base"))
    {ready, _} = CardPlay.play(one, catalog, "p", Action.play_card("up"))
    assert State.actor!(ready, "p").energy == 1
    assert State.zones!(ready, "p").powers == ["base", "up"]

    {waiting, trace} =
      ActivePower.activate(ready, "p", "BGBattleHymnPower", catalog: catalog, combat: true)

    assert ActivePower.preview_transition(ready, "p", "BGBattleHymnPower",
             catalog: catalog,
             combat: true
           ) == {waiting, trace}

    {neutral, _} = Choices.resolve(waiting, "e", combat: true)
    assert State.actor!(neutral, "e").hp == 97
    assert State.actor!(neutral, "other").hp == 100
    assert State.actor!(neutral, "e").vulnerable == 1
    assert State.actor!(neutral, "p").weak == 1
    assert State.actor!(neutral, "p").strength == 8
    wrath = neutral |> Reactions.reset_turn() |> State.put_stance("p", :wrath)

    {waiting, _} =
      ActivePower.activate(wrath, "p", "BGBattleHymnPower", catalog: catalog, combat: true)

    {done, _} = Choices.resolve(waiting, "e", combat: true)
    assert State.actor!(done, "e").hp == 91
    assert State.actor!(done, "other").hp == 100
    assert ActivePower.remaining(done, "p", "BGBattleHymnPower") == 0
    assert State.actor!(done, "p").energy == 1
    assert State.zones!(done, "p").powers == ["base", "up"]
    assert Codec.decode_state(Codec.encode_state(done)) == done
  end

  test "lethal activation ends combat without creating a card play or spending additional Energy" do
    card = Cards.BattleHymn.base()
    catalog = Catalog.new(Cards.BattleHymn.definitions(), %{"power" => card.key})

    initial =
      State.new(%{"p" => Actor.new(:player, 10, 10, energy: 1), "e" => Actor.new(:enemy, 1, 1)})
      |> State.put_zones("p", Zones.new(hand: ["power"]))

    {ready, _} = CardPlay.play(initial, catalog, "p", Action.play_card("power"))
    stats = ready.turn_stats

    {waiting, _} =
      ActivePower.activate(ready, "p", "BGBattleHymnPower", catalog: catalog, combat: true)

    {done, _} = Choices.resolve(waiting, "e", combat: true)
    assert State.outcome(done) == :won
    assert ActivePower.available(done, "p") == []
    assert done.turn_stats == stats
    assert State.actor!(done, "p").energy == 0
  end
end
