defmodule Spire.CardEconomyTest do
  use ExUnit.Case, async: true

  alias Spire.{
    Actor,
    Card,
    CardCost,
    CardEconomy,
    CardMove,
    CardRef,
    Catalog,
    Codec,
    Program,
    Quantity,
    State,
    Zones
  }

  test "discard recovery uses current fixed costs and excludes X-cost cards" do
    blank = Program.sequence([])
    free = Card.new("free", Quantity.literal(:energy, 0), :skill, blank)
    variable = Card.new("variable", CardCost.x(), :skill, blank)
    paid = Card.new("paid", Quantity.literal(:energy, 1), :skill, blank)

    catalog =
      Catalog.new([free, paid, variable], %{"a" => "free", "b" => "paid", "c" => "variable"})

    state =
      State.new(%{"p" => Actor.new(:player, 10, 10)})
      |> State.put_zones("p", Zones.new(discard: ["a", "b", "c"]))

    zero = Quantity.literal(:energy, 0)
    selected = CardMove.new("p", CardRef.relative(:chosen), :discard, :hand)
    top = CardEconomy.on_top_cost("p", zero, selected)
    assert Codec.decode_rule(Codec.encode_rule(top)) == top
    assert {^state, []} = Program.run(state, top, catalog: catalog)

    {next, _} = Program.run(state, CardEconomy.recover_cost("p", zero), catalog: catalog)
    assert State.zones!(next, "p").hand == ["a"]
    assert State.zones!(next, "p").discard == ["b", "c"]
  end
end
