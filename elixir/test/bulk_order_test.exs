defmodule Spire.BulkOrderTest do
  use ExUnit.Case, async: true

  alias Spire.{
    Actor,
    Card,
    CardCost,
    CardFilter,
    Catalog,
    Codec,
    Program,
    Quantity,
    State,
    TurnStats,
    Zones
  }

  test "automatic ordered transfers share selected-copy ordering, numeric costs and stable ties" do
    cards =
      for {key, cost, retain} <- [
            {"zero", Quantity.literal(:energy, 0), false},
            {"x", CardCost.x(), false},
            {"high", Quantity.literal(:energy, 12), false},
            {"tie-a", Quantity.literal(:energy, 2), false},
            {"tie-b", Quantity.literal(:energy, 2), false},
            {"keep", Quantity.literal(:energy, 3), true}
          ] do
        Card.new(key, cost, :skill, Program.sequence([]), retain: retain)
      end

    hand = ["zero", "x", "tie-a", "keep", "high", "tie-b"]
    catalog = Catalog.new(cards, Map.new(cards, &{&1.key, &1.key}))

    initial =
      State.new(%{"p" => Actor.new(:player, 10, 10), "e" => Actor.new(:enemy, 10, 10)})
      |> State.put_zones("p", Zones.new(hand: hand, retained: hand))

    rule =
      Program.transfer_all("p", :hand, :discard, :manual_discard,
        filter: CardFilter.negate(CardFilter.flag(:retain)),
        order_by: :energy_desc
      )

    {done, trace} = Program.run(initial, rule, catalog: catalog)
    assert State.zones!(done, "p").discard == ["high", "x", "tie-a", "tie-b", "zero"]
    assert State.zones!(done, "p").hand == ["keep"]
    assert State.zones!(done, "p").retained == ["keep"]
    assert TurnStats.get(done, "p").manual_discards == 5
    assert TurnStats.get(done, "p").discard_actions == 1

    assert Program.preview(initial, rule, catalog: catalog) == %{
             observation: State.observe(done),
             trace: trace
           }

    assert Codec.decode_rule(Codec.encode_rule(rule)) == rule
    assert Program.mechanics(rule).order_by == :energy_desc
    assert_raise ArgumentError, fn -> Program.run(initial, rule) end
  end
end
