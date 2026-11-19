defmodule Spire.DefeatedStatusTest do
  use ExUnit.Case, async: true
  alias Spire.{Actor, Effect, Program, Quantity, Reactions, State, Trigger}

  test "ordinary damage and direct HP loss clear enemy tokens with distinct Block consequences" do
    for effect <- [
          Effect.damage("e", Quantity.literal(:damage, 6)),
          Effect.lose_hp("e", Quantity.literal(:hp, 1))
        ] do
      state =
        State.new(%{
          "p" => Actor.new(:player, 10, 10),
          "e" => Actor.new(:enemy, 1, 10, block: 5, strength: 4, weak: 2, vulnerable: 3)
        })

      {next, [result]} = Program.run(state, effect)
      enemy = State.actor!(next, "e")

      assert {enemy.hp, enemy.block, enemy.strength, enemy.weak, enemy.vulnerable} ==
               {0, 0, 0, 0, 0}

      assert result.tokens_cleared.strength == 4
      assert result.tokens_cleared.weak == 2
      assert result.tokens_cleared.vulnerable == 3
      assert result.block_consumed + result.tokens_cleared.block == 5
      assert result.block_consumed == if(effect.op == :damage, do: 5, else: 0)

      assert Program.preview(state, effect) == %{
               observation: State.observe(next),
               trace: [result]
             }
    end
  end

  test "new Weak and Vulnerable ignore defeated targets and emit no applied-debuff fact" do
    state =
      State.new(%{
        "p" => Actor.new(:player, 10, 10),
        "e" => Actor.new(:enemy, 0, 10)
      })
      |> Reactions.register(
        "debuff",
        Trigger.new(:debuff_applied, Effect.gain_energy("p", Quantity.literal(:energy, 1)),
          actor: "e"
        )
      )

    rule =
      Program.sequence([
        Effect.apply_weak("e", Quantity.literal(:weak, 2)),
        Effect.apply_vulnerable("e", Quantity.literal(:vulnerable, 2))
      ])

    {next, trace} = Program.run(state, rule)
    assert {State.actor!(next, "e").weak, State.actor!(next, "e").vulnerable} == {0, 0}
    assert Enum.all?(trace, &(&1.ignored_defeated_target and &1.change == 0))
    assert Reactions.available(next) == []
    assert Program.preview(state, rule) == %{observation: State.observe(next), trace: trace}

    {cleaned, _} =
      Program.run(
        next,
        Program.sequence([
          Effect.remove_weak("e", Quantity.literal(:weak, 1)),
          Effect.remove_vulnerable("e", Quantity.literal(:vulnerable, 1))
        ])
      )

    assert {State.actor!(cleaned, "e").weak, State.actor!(cleaned, "e").vulnerable} == {0, 0}
  end

  test "a killed target receives no later debuff even while another enemy keeps combat ongoing" do
    state =
      State.new(%{
        "p" => Actor.new(:player, 10, 10),
        "e" => Actor.new(:enemy, 1, 10),
        "other" => Actor.new(:enemy, 10, 10)
      })

    rule =
      Program.sequence([
        Program.hits("p", ["e"], [Quantity.literal(:damage, 3)]),
        Effect.apply_weak("e", Quantity.literal(:weak, 1)),
        Effect.apply_vulnerable("e", Quantity.literal(:vulnerable, 1))
      ])

    {next, trace} = Program.run(state, rule, combat: true)
    assert State.outcome(next) == :ongoing
    assert {State.actor!(next, "e").weak, State.actor!(next, "e").vulnerable} == {0, 0}
    assert Enum.count(trace, &Map.get(&1, :ignored_defeated_target, false)) == 2
    assert State.actor!(next, "other") == State.actor!(state, "other")
  end

  test "later Strength and Block gains cannot put tokens back on a defeated enemy" do
    state =
      State.new(%{
        "p" => Actor.new(:player, 10, 10),
        "e" => Actor.new(:enemy, 0, 10),
        "other" => Actor.new(:enemy, 10, 10)
      })

    rule =
      Program.sequence([
        Effect.gain_strength("e", Quantity.literal(:strength, 4)),
        Effect.gain_block("e", Quantity.literal(:block, 5))
      ])

    {next, trace} = Program.run(state, rule, combat: true)
    assert {State.actor!(next, "e").strength, State.actor!(next, "e").block} == {0, 0}
    assert Enum.all?(trace, & &1.ignored_defeated_target)
  end

  test "living targets still receive capped debuffs and matching abilities" do
    state =
      State.new(%{
        "p" => Actor.new(:player, 10, 10),
        "e" => Actor.new(:enemy, 1, 10, weak: 2, vulnerable: 2)
      })
      |> Reactions.register(
        "debuff",
        Trigger.new(:debuff_applied, Effect.gain_energy("p", Quantity.literal(:energy, 1)),
          actor: "e"
        )
      )

    {next, trace} =
      Program.run(
        state,
        Program.sequence([
          Effect.apply_weak("e", Quantity.literal(:weak, 2)),
          Effect.apply_vulnerable("e", Quantity.literal(:vulnerable, 2))
        ])
      )

    assert {State.actor!(next, "e").weak, State.actor!(next, "e").vulnerable} == {3, 3}
    refute Enum.any?(trace, & &1.ignored_defeated_target)
    assert length(next.reactions.pending) == 2
  end
end
