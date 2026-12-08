defmodule Spire.DieGuardTest do
  use ExUnit.Case, async: true
  alias Spire.{Actor, Codec, Condition, Die, DieControl, Effect, Program, Quantity, State}

  test "an explicit public guard short-circuits face reads until a die exists" do
    initial = State.new(%{"p" => Actor.new(:player, 10, 10)})

    condition =
      Condition.all([
        Condition.die_rolled(),
        Condition.compare(:lte, Quantity.shared(:die_face), Quantity.literal(:die_face, 3))
      ])

    rule =
      Program.conditional(condition, Effect.gain_strength("p", Quantity.literal(:strength, 1)))

    rule = Codec.decode_rule(Codec.encode_rule(rule))
    refute Condition.evaluate(Condition.die_rolled(), initial)
    assert Program.run(initial, rule) == {initial, []}
    assert Program.preview(initial, rule) == %{observation: State.observe(initial), trace: []}

    assert Program.mechanics(rule).condition.arguments |> hd() == %{
             op: :die_rolled,
             arguments: []
           }

    for face <- 1..6, locked <- [false, true] do
      state = %{initial | die: %Die{initial: face, face: face, locked: locked}}
      assert Condition.evaluate(Condition.die_rolled(), state)
      {done, _} = Program.run(state, rule)
      assert State.actor!(done, "p").strength == if(face <= 3, do: 1, else: 0)
      assert done.rng == state.rng
    end

    assert Condition.bind(condition, Quantity.literal(:count, 2)) == condition
    assert Condition.bind_targets(condition, %{self: "p"}) == condition
    assert Condition.bind_context(condition, %{retained_last_turn: 1}) == condition
  end

  test "strict condition decoding rejects arguments and die-control exchange preserves the guard" do
    rule = Program.conditional(Condition.die_rolled(), Program.sequence([]))
    node = :json.decode(Codec.encode_rule(rule))
    malformed = put_in(node, ["payload", "condition", "arguments"], [1])

    assert_raise ArgumentError, fn ->
      Codec.decode_rule(:json.encode(malformed) |> IO.iodata_to_binary())
    end

    control = DieControl.new(:reroll, condition: Condition.die_rolled())
    assert Codec.decode_die_control(Codec.encode_die_control(control)) == control
  end
end
