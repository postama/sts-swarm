defmodule Spire.Content.BoardGame.Monsters.ShelledParasite do
  @moduledoc false
  alias Spire.{EnemyDefinition, EnemyPattern}
  import Spire.Content.BoardGame.Monsters.Actions

  def definitions do
    script = [
      move([hit([4]), block(2)]),
      move([hit([3]), vulnerable(1), block(2)]),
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
end
