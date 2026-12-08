defmodule Spire.ProgramTest do
  use ExUnit.Case, async: true
  alias Spire.{Actor, Condition, Effect, Program, Quantity, State}

  defp state do
    State.new(%{
      "player" => Actor.new(:player, 5, 10),
      "enemy" => Actor.new(:enemy, 10, 10, block: 2)
    })
  end

  test "effect order controls resource-scaled damage and remains visible in mechanics" do
    gain = Effect.gain_block("player", Quantity.literal(:block, 3))
    damage = Effect.damage("enemy", Quantity.as(:damage, Quantity.resource("player", :block)))
    first = Program.sequence([gain, damage])
    second = Program.sequence([damage, gain])
    {a, trace_a} = Program.run(state(), first)
    {b, trace_b} = Program.run(state(), second)
    assert State.actor!(a, "enemy").hp == 9
    assert State.actor!(b, "enemy").hp == 10
    assert Enum.map(trace_a, & &1.op) == [:gain_block, :damage]
    assert Enum.map(trace_b, & &1.op) == [:damage, :gain_block]
    refute Program.mechanics(first) == Program.mechanics(second)
    assert Program.preview(state(), first) == %{observation: State.observe(a), trace: trace_a}
  end

  test "conditional effects evaluate current state and preserve both branches" do
    damaged = Condition.compare(:lt, Quantity.resource("player", :hp), Quantity.literal(:hp, 10))
    gain = Effect.gain_block("player", Quantity.literal(:block, 2))
    heal = Effect.heal("player", Quantity.literal(:hp, 5))
    conditional = Program.conditional(damaged, gain)
    {yes, _} = Program.run(state(), conditional)
    {no, trace} = Program.run(state(), Program.sequence([heal, conditional]))
    assert State.actor!(yes, "player").block == 2
    assert State.actor!(no, "player").block == 0
    assert length(trace) == 1
    assert Program.mechanics(conditional).condition.op == :lt
    assert Program.mechanics(conditional).yes.op == :gain_block
    assert Program.mechanics(conditional).no.effects == []
    refute Program.mechanics(conditional) == Program.mechanics(gain)
  end

  test "repeat count snapshots on entry, while nested reads evaluate for each effect" do
    state = State.put_actor(state(), "player", Actor.new(:player, 5, 10, block: 2))
    count = Quantity.as(:count, Quantity.resource("player", :block))
    double = Effect.gain_block("player", Quantity.resource("player", :block))
    program = Program.repeat(count, double)
    {next, trace} = Program.run(state, program)
    assert State.actor!(next, "player").block == 8
    assert Enum.map(trace, & &1.block_gained) == [2, 4]
    assert Program.mechanics(program).count.input.resource == :block
    {^state, []} = Program.run(state, Program.repeat(Quantity.literal(:count, 0), double))
  end

  test "repeated hits keep individual consequences rather than one aggregate hit" do
    hit = Effect.damage("enemy", Quantity.literal(:damage, 2))
    {next, trace} = Program.run(state(), Program.repeat(Quantity.literal(:count, 3), hit))
    assert State.actor!(next, "enemy").hp == 6
    assert Enum.map(trace, & &1.hp_lost) == [0, 2, 2]
    assert Enum.map(trace, & &1.block_consumed) == [2, 0, 0]
  end

  test "boolean predicates compose and numeric comparison requires compatible units" do
    yes = Condition.compare(:eq, Quantity.literal(:hp, 1), Quantity.literal(:hp, 1))
    no = Condition.negate(yes)
    assert Condition.evaluate(Condition.all([yes, Condition.any([no, yes])]), state())
    refute Condition.evaluate(Condition.any([no, Condition.all([yes, no])]), state())

    assert_raise FunctionClauseError, fn ->
      Condition.compare(:lt, Quantity.literal(:hp, 1), Quantity.literal(:block, 2))
    end
  end
end
