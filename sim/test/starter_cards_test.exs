defmodule Spire.StarterCardsTest do
  use ExUnit.Case, async: true
  alias Spire.{Action, Actor, Card, CardPlay, Catalog, Codec, State, Zones}
  alias Spire.Content.BoardGame.Cards

  alias Spire.Content.BoardGame.Cards.{
    StrikeRed,
    StrikeGreen,
    StrikeWatcher,
    DefendRed,
    DefendGreen,
    DefendWatcher,
    Neutralize
  }

  test "shared Python replay fixtures cover all seven base/upgrade pairs" do
    for {module, name, count} <- [
          {StrikeRed, "strike_red", 96},
          {StrikeGreen, "strike_green", 96},
          {StrikeWatcher, "strike_watcher", 96},
          {DefendRed, "defend_red", 16},
          {DefendGreen, "defend_green", 16},
          {DefendWatcher, "defend_watcher", 16},
          {Neutralize, "neutralize", 288}
        ] do
      assert Spire.CatalogFixture.verify(module, name) == count
      for card <- module.definitions(), do: assert(Cards.fetch!(card.key) == card)
    end
  end

  test "starter metadata survives mechanics and serialization, with explicit upgrade links" do
    for module <- [StrikeRed, StrikeGreen, StrikeWatcher, DefendRed, DefendGreen, DefendWatcher] do
      base = module.base()
      assert Card.upgraded(base) == module.upgraded()

      for c <- module.definitions() do
        assert c.rarity == :basic
        assert c.tags == [if(c.kind == :attack, do: :starter_strike, else: :starter_defend)]
        assert c.contains_strike == (c.kind == :attack)
        assert Card.mechanics(c).tags == c.tags
        assert Codec.decode_card(Codec.encode_card(c)) == c
      end
    end
  end

  test "Neutralize resolves its hit before new Weak and stops on final-enemy victory" do
    for card <- Neutralize.definitions(), hp <- [1, 20] do
      catalog = Catalog.new(Neutralize.definitions(), %{"c" => card.key})

      state =
        State.new(%{
          "p" => Actor.new(:player, 10, 10, energy: 0),
          "e" => Actor.new(:enemy, hp, 20, vulnerable: 1)
        })
        |> State.put_zones("p", Zones.new(hand: ["c"]))

      {next, trace} = CardPlay.play(state, catalog, "p", Action.play_card("c", "e"))
      assert State.actor!(next, "e").weak == if(hp == 1, do: 0, else: 1)
      assert State.actor!(next, "e").vulnerable == 0
      assert State.zones!(next, "p").discard == ["c"]
      assert hd(trace).op == :spend_energy

      assert CardPlay.preview(state, catalog, "p", Action.play_card("c", "e")) == %{
               observation: State.observe(next),
               trace: trace
             }
    end
  end
end
