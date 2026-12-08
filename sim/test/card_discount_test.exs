defmodule Spire.CardDiscountTest do
  use ExUnit.Case, async: true

  alias Spire.{
    Actor,
    Card,
    CardCost,
    CardCostGrant,
    CardMove,
    Catalog,
    Codec,
    Combat,
    Die,
    Program,
    Quantity,
    State,
    Zones
  }

  test "360 actual Python active-discount cases verify fixed/X costs, flooring and every legal payment" do
    assert Spire.CardDiscountFixture.verify("card_discounts") == 360
  end

  test "grants stack on the selected physical copies, snapshot the retained set, and clear on departure" do
    initial =
      State.new(%{"p" => Actor.new(:player, 10, 10), "e" => Actor.new(:enemy, 100, 100)})
      |> State.put_zones("p", Zones.new(hand: ["a", "b"], retained: ["a"]))

    {ready, _} =
      Program.run(
        initial,
        Program.sequence([
          CardCostGrant.discount_retained("p", Quantity.literal(:energy, 1)),
          CardCostGrant.discount("p", "a", Quantity.literal(:energy, 2))
        ])
      )

    assert State.zones!(ready, "p").cost_discounts == %{"a" => 3}
    assert State.observe(ready).zones["p"].cost_discounts["a"].unit == :energy

    {moved, _} =
      Program.run(
        ready,
        Program.sequence([
          CardMove.new("p", "a", :hand, :discard),
          CardMove.new("p", "a", :discard, :hand)
        ])
      )

    assert State.zones!(moved, "p").cost_discounts == %{}
    assert State.zones!(moved, "p").retained == []
    assert Codec.decode_state(Codec.encode_state(ready)) == ready
  end

  test "discounted fixed costs order discards and waivers still dominate payment" do
    a = Card.new("a", Quantity.literal(:energy, 5), :skill, Program.sequence([]))
    b = Card.new("b", Quantity.literal(:energy, 3), :skill, Program.sequence([]))
    catalog = Catalog.new([a, b], %{"a" => "a", "b" => "b"})

    initial =
      State.new(%{"p" => Actor.new(:player, 10, 10), "e" => Actor.new(:enemy, 100, 100)})
      |> State.put_zones("p", Zones.new(hand: ["a", "b"]))

    {ready, _} =
      Program.run(initial, CardCostGrant.discount("p", "a", Quantity.literal(:energy, 4)))

    assert CardCost.order_copies(["a", "b"], ready, catalog, "p") == ["b", "a"]
    {free, _} = Program.run(ready, CardCostGrant.hand("p"))
    assert Quantity.evaluate(CardCost.effective(a.cost, free, "p", a, "a"), free) == 0
    assert CardCost.discounted(CardCost.x(), ready, "p", "a") == CardCost.x()
  end

  test "a retained copy survives the round while its old discount expires" do
    card =
      Card.new("probe", Quantity.literal(:energy, 3), :skill, Program.sequence([]), retain: true)

    catalog = Catalog.new([card], %{"c" => "probe"})

    state =
      State.new(%{"p" => Actor.new(:player, 10, 10), "e" => Actor.new(:enemy, 100, 100)})
      |> State.put_zones(
        "p",
        Zones.new(hand: ["c"], retained: ["c"], cost_discounts: %{"c" => 2})
      )
      |> Map.put(:die, %Die{initial: 3, face: 3, locked: true})

    combat =
      Combat.new(state, catalog, "p", ["e"], %{"e" => Program.sequence([])},
        phase: :play,
        turn: 1,
        hand_size: 1
      )

    {next, _} = Combat.step(combat, :end_turn)
    assert next.phase == :play
    assert State.zones!(next.state, "p").retained == ["c"]
    assert State.zones!(next.state, "p").cost_discounts == %{}

    assert Quantity.evaluate(
             CardCost.effective(card.cost, next.state, "p", card, "c"),
             next.state
           ) == 3

    assert_raise ArgumentError, fn -> Zones.new(hand: ["a"], cost_discounts: %{"b" => 1}) end
    assert_raise ArgumentError, fn -> Zones.new(hand: ["a"], cost_discounts: %{"a" => 0}) end
  end
end
