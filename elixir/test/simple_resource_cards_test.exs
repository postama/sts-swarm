defmodule Spire.SimpleResourceCardsTest do
  use ExUnit.Case, async: true

  alias Spire.{
    Action,
    Actor,
    CardPlay,
    Catalog,
    Codec,
    Combat,
    Die,
    Program,
    Reactions,
    State,
    Zones
  }

  alias Spire.Content.BoardGame.Cards

  alias Spire.Content.BoardGame.Cards.{
    GhostlyArmor,
    Protect,
    GoodInstincts,
    SwiftStrike,
    Blind,
    Trip,
    LimitBreak
  }

  test "shared Python fixtures cover costs, caps, modifiers, cleanup, previews and exchange" do
    for {module, name, count} <- [
          {GhostlyArmor, "ghostly_armor", 16},
          {Protect, "protect", 16},
          {GoodInstincts, "good_instincts", 16},
          {SwiftStrike, "swift_strike", 96},
          {Blind, "blind", 64},
          {Trip, "trip", 64},
          {LimitBreak, "limit_break", 80}
        ] do
      assert Spire.CatalogFixture.verify(module, name) == count
      for c <- module.definitions(), do: assert(Cards.fetch!(c.key) == c)
    end
  end

  test "Limit Break uses current capped Strength before later attacks and Exhaust abilities" do
    for c <- LimitBreak.definitions(), strength <- [0, 1, 4, 7, 8] do
      catalog =
        Catalog.new(Cards.definitions(), %{
          "feel" => "BGFeel No Pain",
          "limit" => c.key,
          "strike" => "BGSwift Strike"
        })

      initial =
        State.new(%{
          "p" => Actor.new(:player, 10, 10, energy: 2, strength: strength),
          "e" => Actor.new(:enemy, 100, 100)
        })
        |> State.put_zones("p", Zones.new(hand: ["feel", "limit", "strike"]))

      {ready, _} = CardPlay.play(initial, catalog, "p", Action.play_card("feel"))
      {queued, _} = CardPlay.play(ready, catalog, "p", Action.play_card("limit"))
      expected = min(8, 2 * strength)
      assert State.actor!(queued, "p").strength == expected
      assert length(Reactions.available(queued)) == if(c.destination == :exhaust, do: 1, else: 0)

      ready =
        case Reactions.available(queued) do
          [] -> queued
          [id] -> elem(Reactions.resolve(Codec.decode_state(Codec.encode_state(queued)), id), 0)
        end

      {done, _} = CardPlay.play(ready, catalog, "p", Action.play_card("strike", "e"))
      assert State.actor!(done, "e").hp == 99 - expected
      assert State.actor!(done, "p").block == if(c.destination == :exhaust, do: 1, else: 0)
    end
  end

  test "held Ghostly Armor exhausts while Protect retains its physical copy" do
    for {armor, protect} <- Enum.zip(GhostlyArmor.definitions(), Protect.definitions()) do
      catalog =
        Catalog.new(Cards.definitions(), %{"armor" => armor.key, "protect" => protect.key})

      state =
        State.new(%{"p" => Actor.new(:player, 10, 10), "e" => Actor.new(:enemy, 40, 40)})
        |> State.put_zones("p", Zones.new(hand: ["armor", "protect"]))

      state = %{state | die: %Die{initial: 3, face: 3, locked: true}}

      combat =
        Combat.new(state, catalog, "p", ["e"], %{"e" => Program.sequence([])},
          phase: :play,
          turn: 1,
          hand_size: 1
        )

      {queued, _} = Combat.step(combat, :end_turn)
      [id] = Reactions.available(queued.state)
      {done, _} = Combat.step(queued, {:reaction, id})
      assert State.zones!(done.state, "p").exhaust == ["armor"]
      assert State.zones!(done.state, "p").hand == ["protect"]
      assert State.zones!(done.state, "p").retained == ["protect"]
      assert Codec.decode_combat(Codec.encode_combat(done)) == done
    end
  end
end
