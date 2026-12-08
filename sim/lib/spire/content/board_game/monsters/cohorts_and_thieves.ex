defmodule Spire.Content.BoardGame.Monsters.CohortsAndThieves do
  @moduledoc false
  alias Spire.{EnemyDefinition, EnemyEscape, EnemyPattern, PowerChange, Quantity, Target}
  alias Spire.Content.BoardGame.Powers.{Regrow, Thievery}
  import Spire.Content.BoardGame.Monsters.Actions

  def definitions, do: darklings() ++ looters() ++ [mugger()]

  defp darklings do
    actions = %{
      ?2 => [hit([2, 2])],
      ?S => [block(3), strength(1)],
      ?3 => [hit([3]), heal(2, :self)]
    }

    setup = power(Regrow.definition(), 1)

    fixed =
      EnemyDefinition.new(
        "BGDarkling_----",
        8,
        EnemyPattern.new(
          setup: setup,
          script: [move(actions[?S]), move(actions[?2])],
          loop_start: 0
        )
      )

    for pattern <- ["2S3", "32S", "S32"], reduce: [fixed] do
      definitions ->
        enemy = EnemyPattern.new(setup: setup, die_moves: die_moves(pattern, actions))
        [EnemyDefinition.new("BGDarkling_" <> pattern, 8, enemy) | definitions]
    end
  end

  defp looters do
    script = [move([hit([2])]), move([hit([3]), block(1)]), escape()]

    for {suffix, hp} <- [{"", 9}, {"_a7", 7}, {"_hard", 10}],
        do: thief("BGLooter" <> suffix, hp, script)
  end

  defp mugger do
    thief("BGMugger", 12, [
      move([hit([2]), block(1)]),
      move([hit([2])]),
      move([hit([4]), block(2)]),
      escape()
    ])
  end

  defp thief(key, hp, script),
    do:
      EnemyDefinition.new(
        key,
        hp,
        EnemyPattern.new(setup: power(Thievery.definition(), 2), script: script)
      )

  defp escape, do: move([EnemyEscape.new(Target.relative(:self), Target.relative(:row_player))])

  defp power(definition, stacks),
    do:
      PowerChange.new(
        :apply_power,
        Target.relative(:self),
        definition,
        Quantity.literal(:count, stacks)
      )
end
