defmodule Spire.Content.BoardGame.Monsters.Timed do
  @moduledoc false
  alias Spire.{EnemyDefinition, EnemyPattern, PowerChange, Program, Quantity, Shuffle, Target}
  alias Spire.Content.BoardGame.Cards.{Burn, Slimed}

  alias Spire.Content.BoardGame.Powers.{
    BeatOfDeath,
    Explosive,
    Fading,
    IntangibleEnemy,
    InvincibleEnemy,
    Shifting
  }

  import Spire.Content.BoardGame.Monsters.Actions

  def definitions, do: [exploder(), transient()] ++ nemeses() ++ hearts()

  defp exploder do
    pattern =
      EnemyPattern.new(
        setup: power(Explosive.definition(), 3),
        script: [move([hit([3])]), move([]), move([hit([10], :party)])]
      )

    EnemyDefinition.new("BGExploder", 8, pattern)
  end

  defp transient do
    pattern =
      EnemyPattern.new(
        setup: Program.sequence([power(Fading.definition(), 4), power(Shifting.definition(), 1)]),
        script: for(damage <- [6, 9, 12, 15], do: move([hit([damage])]))
      )

    EnemyDefinition.new("BGTransient", 99, pattern)
  end

  defp nemeses do
    immunity = power(IntangibleEnemy.definition(), 1)

    for {suffix, hp, first, scythe, burn, later_burn, fire_hits} <- [
          {"", 30, 4, 7, 4, 1, 2},
          {"_a1", 35, 5, 8, 5, 1, 2},
          {"_a12", 36, 6, 8, 5, 2, 3}
        ] do
      moves = [
        move([status(Burn.base(), burn, :discard, :party)]),
        move([hit([first], :party)], intent: [immunity]),
        move([
          hit(List.duplicate(2, fire_hits), :party),
          status(Burn.base(), later_burn, :discard, :party)
        ]),
        move([hit([scythe], :party)], intent: [immunity])
      ]

      EnemyDefinition.new(
        "BGNemesis" <> suffix,
        hp,
        EnemyPattern.new(script: moves, loop_start: 2)
      )
    end
  end

  defp hearts do
    for {suffix, hp, floor, cap, gain, card} <- [
          {"", 100, 50, 3, 1, Slimed.base()},
          {"_a11", 120, 60, 5, 2, Burn.base()}
        ] do
      invincible = InvincibleEnemy.definition(floor)
      beat = BeatOfDeath.definition(cap)
      party = Target.relative(:all_players)

      moves = [
        move([
          weak(1, :party),
          vulnerable(1, :party),
          status(card, 5, :draw_top, :party),
          Shuffle.new(party)
        ]),
        move([hit([5], :party)]),
        move([hit([2, 2, 2], :party)]),
        move([strength(2), power(beat, gain), power(invincible, 1, :remove_power)])
      ]

      pattern =
        EnemyPattern.new(
          setup: Program.sequence([power(invincible, 1), power(beat, 1)]),
          script: moves,
          loop_start: 1
        )

      EnemyDefinition.new("BGCorruptHeart" <> suffix, hp, pattern)
    end
  end

  defp power(definition, n, op \\ :apply_power),
    do: PowerChange.new(op, Target.relative(:self), definition, Quantity.literal(:count, n))
end
