defmodule Spire.IronWaveTest do
  use ExUnit.Case, async: true

  alias Spire.{
    Action,
    Actor,
    Autoplay,
    Card,
    CardPlay,
    Catalog,
    Choices,
    Codec,
    Program,
    State,
    TurnStats,
    Zones
  }

  alias Spire.Content.BoardGame.Cards
  alias Spire.Content.BoardGame.Cards.{IronWave, IronWaveSpear, IronWaveShield}

  test "96 source scenarios verify original targets, both options, modifiers, caps and one parent lifecycle" do
    assert Spire.CardOptionFixture.verify(IronWave, "iron_wave") == 96

    for c <- IronWave.definitions() ++ IronWaveSpear.definitions() ++ IronWaveShield.definitions() do
      assert Cards.fetch!(c.key) == c
      assert Codec.decode_card(Codec.encode_card(c)) == c
      assert Card.mechanics(%{c | key: "renamed"}) == Card.mechanics(c)
    end
  end

  test "Spear and Shield cannot be independently played or autoplayed as cards" do
    for option <- [IronWaveSpear.base(), IronWaveShield.base()] do
      catalog = Catalog.new([option], %{"option" => option.key})

      state =
        State.new(%{"p" => Actor.new(:player, 10, 10), "e" => Actor.new(:enemy, 20, 20)})
        |> State.put_zones("p", Zones.new(hand: ["option"]))

      assert CardPlay.legal_actions(state, catalog, "p") == []

      assert_raise ArgumentError, fn ->
        CardPlay.play(state, catalog, "p", Action.play_card("option", "e"))
      end

      {done, trace} =
        Program.run(state, Autoplay.new("p", "option", :hand), combat: true, catalog: catalog)

      assert State.actor!(done, "e").hp == 20
      assert State.actor!(done, "p").block == 0
      assert Enum.any?(trace, &match?(%{op: :autoplay_skipped, reason: :unplayable}, &1))
      assert TurnStats.get(done, "p").cards_played == 0
    end
  end

  test "a final-enemy hit stops later Block but still cleans up the parent once" do
    for {card, index} <- [
          {IronWave.base(), nil},
          {IronWave.upgraded(), 0},
          {IronWave.upgraded(), 1}
        ] do
      catalog = Catalog.new(IronWave.definitions(), %{"copy" => card.key})

      initial =
        State.new(%{
          "p" => Actor.new(:player, 10, 10, energy: 1, block: 5),
          "e" => Actor.new(:enemy, 1, 20)
        })
        |> State.put_zones("p", Zones.new(hand: ["copy"]))

      {waiting, _} = CardPlay.play(initial, catalog, "p", Action.play_card("copy", "e"))

      done =
        if is_nil(index),
          do: waiting,
          else:
            elem(
              Choices.resolve(Codec.decode_state(Codec.encode_state(waiting)), index,
                combat: true
              ),
              0
            )

      assert State.outcome(done) == :won
      assert State.actor!(done, "p").block == 5
      assert State.zones!(done, "p").discard == ["copy"]
      assert TurnStats.get(done, "p").cards_played == 1
      assert TurnStats.get(done, "p").attacks_played == 1
    end
  end

  test "the option hit owns one original Attack's Weak and Vulnerable lifetime" do
    catalog = Catalog.new(IronWave.definitions(), %{"wave" => "BGIron Wave+"})

    initial =
      State.new(%{
        "p" => Actor.new(:player, 10, 10, energy: 1, strength: 2, weak: 1),
        "e" => Actor.new(:enemy, 20, 20, vulnerable: 1)
      })
      |> State.put_zones("p", Zones.new(hand: ["wave"]))

    {waiting, _} = CardPlay.play(initial, catalog, "p", Action.play_card("wave", "e"))
    assert State.actor!(waiting, "p").weak == 1
    assert State.actor!(waiting, "e").vulnerable == 1
    assert TurnStats.get(waiting, "p").attacks_played == 0

    for {index, damage} <- [{0, 4}, {1, 3}] do
      {done, _} = Choices.resolve(waiting, index, combat: true)
      assert State.actor!(done, "e").hp == 20 - damage
      assert State.actor!(done, "e").vulnerable == 0
      assert State.actor!(done, "p").weak == 0
      assert TurnStats.get(done, "p").attacks_played == 1
    end
  end
end
