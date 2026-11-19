defmodule Spire.ReflexTest do
  use ExUnit.Case, async: true

  alias Spire.{
    Action,
    Actor,
    Card,
    CardAbilities,
    CardMove,
    CardPlay,
    Catalog,
    Choices,
    Codec,
    Program,
    Quantity,
    Reactions,
    State,
    Zones
  }

  alias Spire.Content.BoardGame.Cards
  alias Spire.Content.BoardGame.Cards.Reflex
  @fixtures __DIR__ |> Path.join("fixtures/reflex.json") |> File.read!() |> :json.decode()

  test "12 manual-discard outcomes match Python piles and RNG, including drawing Reflex again" do
    idle = Card.new("idle", Quantity.literal(:energy, 0), :skill, Program.sequence([]))

    for example <- @fixtures["cases"] do
      key = example["key"]

      copies =
        Map.new(["idle" | example["draw"] ++ example["before_discard"]], &{&1, "idle"})
        |> Map.put(key, key)

      catalog = Catalog.new(Reflex.definitions() ++ [idle], copies)

      initial =
        State.new(
          %{"p" => Actor.new(:player, 10, 10, energy: 6), "e" => Actor.new(:enemy, 20, 20)},
          example["seed"]
        )
        |> State.put_zones(
          "p",
          Zones.new(
            hand: [key, "idle"],
            draw: example["draw"],
            discard: example["before_discard"],
            retained: [key]
          )
        )
        |> CardAbilities.sync(catalog, "p")

      refute Enum.any?(CardPlay.legal_actions(initial, catalog, "p"), &(&1.copy == key))

      {queued, _} =
        CardMove.resolve(initial, CardMove.new("p", key, :hand, :discard, :manual_discard))

      [id] = Reactions.available(queued)
      assert State.zones!(queued, "p").retained == []
      assert Reactions.preview(queued, id).status == :requires_chance
      assert Codec.decode_state(Codec.encode_state(queued)) == queued
      {drawn, _} = Reactions.resolve(queued, id)
      assert State.zones!(drawn, "p").hand == example["hand"]
      assert State.zones!(drawn, "p").draw == example["after_draw"]
      assert State.zones!(drawn, "p").discard == example["discard"]
      assert drawn.rng.state == example["rng_state"]
      card = Cards.fetch!(key)
      assert Codec.decode_card(Codec.encode_card(card)) == card
      assert Card.mechanics(%{card | key: "unfamiliar"}) == Card.mechanics(card)
    end
  end

  test "Survivor discarding Reflex draws after cleanup; end-turn discard and Exhaust do not trigger it" do
    catalog =
      Catalog.new(Cards.definitions(), %{"survivor" => "BGSurvivor", "reflex" => "BGReflex"})

    initial =
      State.new(%{"p" => Actor.new(:player, 10, 10, energy: 3), "e" => Actor.new(:enemy, 20, 20)})
      |> State.put_zones("p", Zones.new(hand: ["survivor", "reflex"]))

    {waiting, _} = CardPlay.play(initial, catalog, "p", Action.play_card("survivor"))
    {queued, _} = Choices.resolve(waiting, ["reflex"])
    assert State.zones!(queued, "p").discard == ["reflex", "survivor"]
    [id] = Reactions.available(queued)
    {drawn, _} = Reactions.resolve(queued, id)
    assert Enum.sort(State.zones!(drawn, "p").hand) == ["reflex", "survivor"]
    assert State.zones!(drawn, "p").discard == []
    refute Enum.any?(CardPlay.legal_actions(drawn, catalog, "p"), &(&1.copy == "reflex"))

    for {destination, reason} <- [{:discard, :end_turn}, {:exhaust, :effect}] do
      s =
        initial
        |> State.put_zones("p", Zones.new(hand: ["reflex"]))
        |> CardAbilities.sync(catalog, "p")

      {next, _} = CardMove.resolve(s, CardMove.new("p", "reflex", :hand, destination, reason))
      assert next.reactions.pending == []
    end
  end
end
