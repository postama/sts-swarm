defmodule Spire.EnemyIterationTest do
  use ExUnit.Case, async: true
  alias Spire.{Actor, Codec, Effect, EnemySelection, Program, Quantity, State, Target}

  defp initial do
    State.new(%{
      "p" => Actor.new(:player, 10, 10),
      "a" => Actor.new(:enemy, 10, 10),
      "b" => Actor.new(:enemy, 10, 10),
      "dead" => Actor.new(:enemy, 0, 10)
    })
  end

  test "each enemy has its own live quantity and nested selection bindings stay scoped" do
    chosen = Target.relative(:chosen_enemy)

    inner =
      Program.each_enemy(EnemySelection.all(), Effect.lose_hp(chosen, Quantity.literal(:hp, 1)))

    body =
      Program.sequence([
        Effect.lose_hp(chosen, Quantity.literal(:hp, 1)),
        inner,
        Effect.lose_hp(chosen, Quantity.literal(:hp, 2))
      ])

    rule = Program.each_enemy(EnemySelection.all(), body)
    rule = Program.bind_targets(rule, %{chosen_enemy: "p"})
    {done, trace} = Program.run(initial(), rule)
    assert State.actor!(done, "a").hp == 5
    assert State.actor!(done, "b").hp == 5
    assert State.actor!(done, "p").hp == 10
    assert Enum.map(trace, & &1.target) == ["a", "a", "b", "a", "b", "a", "b", "b"]
    assert Codec.decode_rule(Codec.encode_rule(rule)) == rule
    assert Program.preview(initial(), rule) == %{observation: State.observe(done), trace: trace}
  end

  test "entry snapshot skips later deaths and preserves per-target repeated damage without Attack modifiers" do
    chosen = Target.relative(:chosen_enemy)
    state = initial()
    a = Program.hits("a", ["p"], List.duplicate(Quantity.literal(:damage, 0), 2))
    b = Program.hits("b", ["p"], List.duplicate(Quantity.literal(:damage, 0), 3))
    state = %{state | enemy_intents: %{"a" => a, "b" => b}}

    rule =
      Program.each_enemy(
        EnemySelection.all(),
        Program.repeat(
          Quantity.intended_hits(chosen),
          Effect.damage(chosen, Quantity.literal(:damage, 1))
        )
      )

    {done, trace} = Program.run(state, rule)
    assert {State.actor!(done, "a").hp, State.actor!(done, "b").hp} == {8, 7}
    assert length(trace) == 5
    assert Codec.decode_state(Codec.encode_state(done)) == done

    killing =
      Program.each_enemy(
        EnemySelection.all(),
        Program.sequence([
          Effect.damage(chosen, Quantity.literal(:damage, 1)),
          Effect.lose_hp("b", Quantity.literal(:hp, 10))
        ])
      )

    {done, trace} = Program.run(initial(), killing)
    assert State.actor!(done, "a").hp == 9
    assert State.actor!(done, "b").hp == 0
    assert length(trace) == 2
  end

  test "per-enemy choices preserve their bound target and remaining iteration across worker exchange" do
    chosen = Target.relative(:chosen_enemy)

    choice =
      Spire.ChooseOption.new("p", [
        Effect.lose_hp(chosen, Quantity.literal(:hp, 2)),
        Program.sequence([])
      ])

    rule = Program.each_enemy(EnemySelection.all(), choice)
    {waiting, _} = Program.run(initial(), rule)
    assert waiting.pending_choice != nil
    {second, _} = Spire.Choices.resolve(Codec.decode_state(Codec.encode_state(waiting)), 0)
    assert {State.actor!(second, "a").hp, State.actor!(second, "b").hp} == {8, 10}
    assert second.pending_choice != nil
    {done, _} = Spire.Choices.resolve(Codec.decode_state(Codec.encode_state(second)), 1)
    assert done.pending_choice == nil
    assert {State.actor!(done, "a").hp, State.actor!(done, "b").hp} == {8, 10}
  end
end
