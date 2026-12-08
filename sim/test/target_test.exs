defmodule Spire.TargetTest do
  use ExUnit.Case, async: true

  alias Spire.{
    Actor,
    Codec,
    Condition,
    Effect,
    Event,
    Program,
    Quantity,
    Reactions,
    State,
    Target,
    Trigger
  }

  test "one immutable rule binds to different owners and targets without changing its mechanics" do
    own = Target.relative(:self)
    enemy = Target.relative(:target)
    condition = Condition.compare(:gt, Quantity.resource(own, :hp), Quantity.literal(:hp, 0))
    damage = Effect.damage(enemy, Quantity.as(:damage, Quantity.resource(own, :block)))
    rule = Program.conditional(condition, Program.repeat(Quantity.literal(:count, 2), damage))

    state =
      State.new(%{
        "alice" => Actor.new(:player, 5, 10, block: 2),
        "bob" => Actor.new(:player, 5, 10, block: 3),
        "cultist" => Actor.new(:enemy, 10, 10)
      })

    a = Program.bind_targets(rule, %{self: "alice", target: "cultist"})
    b = Program.bind_targets(rule, %{self: "bob", target: "cultist"})
    {next_a, _} = Program.run(state, a)
    {next_b, _} = Program.run(state, b)
    assert State.actor!(next_a, "cultist").hp == 6
    assert State.actor!(next_b, "cultist").hp == 4
    assert Codec.decode_rule(Codec.encode_rule(rule)) == rule
    assert Program.mechanics(rule).yes.body.target == %{binding: :target}
    assert Program.mechanics(rule).yes.body.amount.input.actor == %{binding: :self}
    assert_raise KeyError, fn -> Program.bind_targets(rule, %{self: "alice"}) end
  end

  test "literal actor IDs cannot be confused with relative actor bindings" do
    literal = Effect.gain_block("self", Quantity.literal(:block, 1))
    relative = Effect.gain_block(Target.relative(:self), Quantity.literal(:block, 1))
    refute Effect.mechanics(literal) == Effect.mechanics(relative)
    assert Program.bind_targets(literal, %{self: "alice"}).target == "self"
    assert Program.bind_targets(relative, %{self: "alice"}).target == "alice"
  end

  test "a source-relative trigger binds event matching, conditions and its body consistently" do
    own = Target.relative(:self)

    trigger =
      Trigger.new(
        :turn_start,
        Effect.gain_block(own, Quantity.literal(:block, 2)),
        actor: own,
        condition: Condition.compare(:lt, Quantity.resource(own, :hp), Quantity.literal(:hp, 10))
      )

    assert Codec.decode_trigger(Codec.encode_trigger(trigger)) == trigger
    bound = Trigger.bind_targets(trigger, %{self: "player"})

    state =
      State.new(%{"player" => Actor.new(:player, 5, 10)})
      |> Reactions.register("source", bound)
      |> Reactions.record(Event.new(:turn_start, "player", Quantity.literal(:count, 1)))

    [id] = Reactions.available(state)
    {next, _} = Reactions.resolve(state, id)
    assert State.actor!(next, "player").block == 2
  end
end
