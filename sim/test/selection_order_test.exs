defmodule Spire.SelectionOrderTest do
  use ExUnit.Case, async: true

  alias Spire.{
    Actor,
    Card,
    CardMove,
    CardRef,
    Catalog,
    ChooseCards,
    Choices,
    Codec,
    Condition,
    Program,
    Quantity,
    State,
    Target,
    Zones
  }

  test "selected transfers use descending effective Energy cost with stable ties and live context" do
    retained_cost =
      Quantity.conditional(
        Condition.compare(
          :eq,
          Quantity.played_card(:retained_last_turn),
          Quantity.literal(:count, 1)
        ),
        Quantity.literal(:energy, 3),
        Quantity.literal(:energy, 0)
      )

    cards = [
      Card.new("one", Quantity.literal(:energy, 1), :skill, Program.sequence([])),
      Card.new("variable", retained_cost, :skill, Program.sequence([])),
      Card.new("two", Quantity.literal(:energy, 2), :skill, Program.sequence([]))
    ]

    catalog = Catalog.new(cards, %{"a" => "one", "b" => "variable", "c" => "two", "d" => "one"})

    state =
      State.new(%{"p" => Actor.new(:player, 10, 10), "e" => Actor.new(:enemy, 10, 10)})
      |> State.put_zones("p", Zones.new(hand: ["a", "b", "c", "d"], retained: ["b"]))

    rule =
      ChooseCards.new(
        Target.relative(:self),
        :hand,
        Quantity.literal(:count, 0),
        Quantity.literal(:count, 4),
        CardMove.new(
          Target.relative(:self),
          CardRef.relative(:chosen),
          :hand,
          :discard,
          :manual_discard
        ),
        timing: :simultaneous,
        order_by: :energy_desc
      )
      |> Program.bind_targets(%{self: "p"})

    {waiting, _} =
      Program.run(state, Codec.decode_rule(Codec.encode_rule(rule)), catalog: catalog)

    {next, trace} =
      Choices.resolve(Codec.decode_state(Codec.encode_state(waiting)), ["a", "b", "c", "d"])

    assert State.zones!(next, "p").discard == ["b", "c", "a", "d"]

    assert Choices.preview(waiting, ["a", "b", "c", "d"]) == %{
             observation: State.observe(next),
             trace: trace
           }

    assert Program.mechanics(rule).order_by == :energy_desc
    assert_raise ArgumentError, fn -> Program.run(state, rule) end
  end
end
