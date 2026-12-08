defmodule Spire.PrintedCostTest do
  use ExUnit.Case, async: true

  alias Spire.{
    Action,
    Actor,
    Card,
    CardCost,
    CardPlay,
    Catalog,
    Codec,
    Effect,
    PowerChange,
    Program,
    Quantity,
    Resolver,
    State,
    Zones
  }

  alias Spire.Content.BoardGame.{Cards, Powers}
  @fixtures __DIR__ |> Path.join("fixtures/printed_costs.json") |> File.read!() |> :json.decode()

  test "actual source printed costs remain distinct from effective costs and X payments" do
    assert length(@fixtures["cases"]) == 8

    for ex <- @fixtures["cases"] do
      card = Cards.fetch!(ex["key"])

      if ex["printed_cost"] == -1 do
        assert card.printed_cost == CardCost.x()
      else
        assert card.printed_cost == Quantity.literal(:energy, ex["printed_cost"])
      end

      assert Codec.decode_card(Codec.encode_card(card)) == card
    end

    assert Enum.all?(Cards.definitions(), &(not is_nil(&1.printed_cost)))
  end

  test "HP-loss cost changes and free-play waivers do not rewrite printed values" do
    for card <- Cards.BloodForBlood.definitions() ++ Cards.MasterfulStab.definitions() do
      catalog = Catalog.new([card], %{"probe" => card.key})

      state =
        State.new(%{
          "p" => Actor.new(:player, 10, 10, energy: 6),
          "e" => Actor.new(:enemy, 100, 100)
        })
        |> State.put_zones("p", Zones.new(hand: ["probe"]))

      {hurt, _} = Resolver.resolve(state, Effect.lose_hp("p", Quantity.literal(:hp, 1)))
      bound = CardCost.bind_targets(card.cost, %{self: "p", source_card: "probe"})
      assert Quantity.evaluate(bound, hurt) != Quantity.evaluate(bound, state)

      {free, _} =
        PowerChange.resolve(
          hurt,
          PowerChange.new(
            :apply_power,
            "p",
            Powers.FreeCard.definition(),
            Quantity.literal(:count, 1)
          )
        )

      {done, _} = CardPlay.play(free, catalog, "p", Action.play_card("probe", "e"))
      assert State.actor!(done, "p").energy == 6
      assert Catalog.card!(catalog, "probe").printed_cost == card.printed_cost
      assert Card.mechanics(card).printed_cost == CardCost.mechanics(card.printed_cost)
    end
  end

  test "dynamic costs need explicit base metadata, and invalid printed units or waived X are rejected" do
    dynamic = Quantity.resource("p", :energy)
    card = Card.new("generic", dynamic, :skill, Program.sequence([]))
    assert card.printed_cost == nil
    assert Codec.decode_card(Codec.encode_card(card)) == card

    assert_raise ArgumentError, fn ->
      Card.new("bad", dynamic, :skill, Program.sequence([]),
        printed_cost: Quantity.literal(:count, 2)
      )
    end

    assert_raise ArgumentError, fn ->
      Card.new("bad", dynamic, :skill, Program.sequence([]), printed_cost: dynamic)
    end

    assert_raise ArgumentError, fn ->
      Card.new("bad", CardCost.x(), :skill, Program.sequence([]),
        printed_cost: %{CardCost.x() | waived: true}
      )
    end
  end
end
