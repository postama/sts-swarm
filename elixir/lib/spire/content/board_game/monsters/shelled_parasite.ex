defmodule Spire.Content.BoardGame.Monsters.ShelledParasite do
  @moduledoc false
  alias Spire.{
    EnemyDefinition,
    EnemyPattern,
    EnemySelection,
    PowerChange,
    Program,
    Quantity,
    Target
  }

  alias Spire.Content.BoardGame.Powers.VulnerableWatch
  import Spire.Content.BoardGame.Monsters.Actions

  def definitions do
    script = [
      move([hit([4]), block(2)]),
      move([hit([3]), vulnerable(1), block(2), watch_other_attackers()]),
      move([hit([2], :party), block(2)])
    ]

    for {suffix, hp} <- [{"", 18}, {"_a7", 16}],
        do:
          EnemyDefinition.new(
            "BGShelledParasite" <> suffix,
            hp,
            EnemyPattern.new(script: script, loop_start: 1)
          )
  end

  defp watch_other_attackers do
    selection = EnemySelection.other_attacking(Target.relative(:self))

    apply =
      PowerChange.new(
        :apply_power,
        Target.relative(:chosen_enemy),
        VulnerableWatch.definition(),
        Quantity.literal(:count, 1)
      )

    Program.each_enemy(selection, apply)
  end
end
