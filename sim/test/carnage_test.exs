defmodule Spire.CarnageTest do
  use ExUnit.Case, async: true

  alias Spire.{
    Action,
    Actor,
    Card,
    CardAbilities,
    CardPlay,
    Catalog,
    Codec,
    Combat,
    Program,
    Quantity,
    Reactions,
    State,
    Trigger,
    Zones
  }

  alias Spire.Content.BoardGame.Cards
  alias Spire.Content.BoardGame.Cards.Carnage

  test "96 Python plays compare modifiers, payment, cleanup, previews and definition exchange" do
    assert Spire.CatalogFixture.verify(Carnage, "carnage") == 96
  end

  test "played Carnage discards; held Carnage exhausts and Dark Embrace protects the drawn copy" do
    idle = Card.new("idle", Quantity.literal(:energy, 0), :skill, Program.sequence([]))

    for card <- Carnage.definitions() do
      catalog =
        Catalog.new(Cards.definitions() ++ [idle], %{
          "dark" => "BGDark Embrace+",
          "played" => card.key,
          "held" => card.key,
          "drawn" => card.key,
          "normal" => "idle"
        })

      state =
        State.new(%{"p" => Actor.new(:player, 10, 10), "e" => Actor.new(:enemy, 40, 40)})
        |> State.put_zones(
          "p",
          Zones.new(hand: ["dark", "played", "held", "normal"], draw: ["drawn"])
        )

      combat =
        Combat.new(state, catalog, "p", ["e"], %{"e" => Program.sequence([])}, hand_size: 1)

      {combat, _} = Combat.start(combat)

      state =
        combat.state
        |> State.put_zones(
          "p",
          Zones.new(
            hand: ["dark", "played", "held", "normal"],
            draw: ["drawn"],
            known_top: ["drawn"]
          )
        )
        |> CardAbilities.sync(catalog, "p")
        |> Reactions.register("boundary", Trigger.new(:enemy_turn_start, Program.sequence([])))

      {state, _} = CardPlay.play(state, catalog, "p", Action.play_card("dark"))
      {state, _} = CardPlay.play(state, catalog, "p", Action.play_card("played", "e"))
      assert State.zones!(state, "p").discard == ["played"]
      assert State.zones!(state, "p").exhaust == []
      assert Reactions.available(state) == []
      assert State.actor!(state, "p").energy == 0

      {queued, trace} = Combat.step(%{combat | state: state}, :end_turn)

      assert Combat.preview(%{combat | state: state}, :end_turn) == %{
               observation: Combat.observe(queued),
               trace: trace
             }

      assert Codec.decode_combat(Codec.encode_combat(queued)) == queued
      [id] = Reactions.available(queued.state)
      {exhausted, _} = Combat.step(queued, {:reaction, id})
      assert State.zones!(exhausted.state, "p").exhaust == ["held"]
      [id] = Reactions.available(exhausted.state)
      {drawn, _} = Combat.step(exhausted, {:reaction, id})
      assert State.zones!(drawn.state, "p").hand == ["normal", "drawn"]
      assert Combat.legal_actions(drawn) == [{:discard, "normal"}]
      {done, _} = Combat.step(drawn, {:discard, "normal"})
      assert State.zones!(done.state, "p").hand == ["drawn"]
      assert State.zones!(done.state, "p").exhaust == ["held"]
      assert State.zones!(done.state, "p").discard == ["played", "normal"]
      assert State.zones!(done.state, "p").retained == []
    end
  end
end
