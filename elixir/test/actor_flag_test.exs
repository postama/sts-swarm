defmodule Spire.ActorFlagTest do
  use ExUnit.Case, async: true
  alias Spire.{Actor, Codec, Condition, Effect, Program, Quantity, State, Target}

  test "minion eligibility is a visible boolean actor input with typed predicate binding" do
    for minion <- [false, true] do
      state =
        State.new(%{
          "p" => Actor.new(:player, 10, 10),
          "e" => Actor.new(:enemy, 3, 3, minion: minion)
        })

      condition =
        Condition.actor_flag(Target.relative(:target), :minion, false)
        |> Condition.bind_targets(%{target: "e"})
        |> Condition.bind(Quantity.literal(:count, 4))
        |> Condition.bind_context(%{})

      assert Condition.evaluate(condition, state) == not minion

      rule =
        Program.conditional(condition, Effect.gain_strength("p", Quantity.literal(:strength, 1)))

      {done, _} = Program.run(state, rule)
      assert State.actor!(done, "p").strength == if(minion, do: 0, else: 1)
      assert State.observe(done).actors["e"].minion == minion
      assert Codec.decode_rule(Codec.encode_rule(rule)) == rule
      assert Codec.decode_state(Codec.encode_state(done)) == done
    end

    assert_raise ArgumentError, fn -> Actor.new(:player, 10, 10, minion: true) end
    assert_raise ArgumentError, fn -> Actor.new(:enemy, 3, 3, minion: 1) end
  end
end
