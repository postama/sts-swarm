defmodule Spire.Content.BoardGame.Cards.CripplingCloud do
  @moduledoc "Crippling Cloud and upgrade (chosen-row targeting); printed-card verification pending."
  alias Spire.{Card, ChooseEnemy, Effect, EnemySelection, Program, Quantity, Target}
  def base, do: definition("BGCripplingCloud", 1, upgrade: upgraded())
  def upgraded, do: definition("BGCripplingCloud+", 2, [])
  def definitions, do: [base(), upgraded()]

  defp definition(key, poison, options) do
    row = EnemySelection.row(Target.relative(:chosen_enemy))

    Card.new(
      key,
      Quantity.literal(:energy, 2),
      :skill,
      ChooseEnemy.new(
        Target.relative(:self),
        :enemy_row,
        Program.sequence([
          Effect.apply_poison(row, Quantity.literal(:poison, poison)),
          Effect.apply_weak(row, Quantity.literal(:weak, 1))
        ])
      ),
      options ++ [destination: :exhaust, rarity: :uncommon, character: :silent]
    )
  end
end
