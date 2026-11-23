defmodule Spire.CarriedGoldTest do
  use ExUnit.Case, async: true
  alias Spire.{Actor, Codec, Condition, Effect, Program, Quantity, State, Target}

  test "carried Gold remains a typed live combat input through conditions, effects and exchange" do
    gold = Quantity.resource(Target.relative(:self), :gold) |> Quantity.bind_targets(%{self: "p"})
    condition = Condition.compare(:gte, gold, Quantity.literal(:gold, 10))

    amount =
      Quantity.conditional(condition, Quantity.literal(:block, 2), Quantity.literal(:block, 1))

    rule = Effect.gain_block("p", amount)

    for value <- [0, 1, 9, 10, 11, 100] do
      state =
        State.new(%{
          "p" => Actor.new(:player, 10, 10, gold: value),
          "e" => Actor.new(:enemy, 10, 10)
        })

      assert Quantity.evaluate(gold, state) == value

      assert Quantity.mechanics(gold) == %{
               unit: :gold,
               op: :resource,
               actor: "p",
               resource: :gold
             }

      {next, trace} = Program.run(state, rule)
      assert State.actor!(next, "p").block == if(value >= 10, do: 2, else: 1)
      assert State.observe(next).actors["p"].gold == value
      assert State.actor!(next, "p").gold == value
      assert Codec.decode_state(Codec.encode_state(next)) == next
      assert Program.preview(state, rule) == %{observation: State.observe(next), trace: trace}
    end

    assert Codec.decode_rule(Codec.encode_rule(rule)) == rule
    assert_raise ArgumentError, fn -> Actor.new(:player, 10, 10, gold: -1) end
    assert_raise ArgumentError, fn -> Actor.new(:enemy, 10, 10, gold: 1) end

    assert_raise FunctionClauseError, fn ->
      Condition.compare(:gte, gold, Quantity.literal(:count, 10))
    end
  end
end
