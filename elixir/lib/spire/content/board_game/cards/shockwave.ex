defmodule Spire.Content.BoardGame.Cards.Shockwave do
  @moduledoc "Shockwave and upgrade; chosen-row Python/imported text reference, fresh printed check pending."
  alias Spire.{Card, ChooseEnemy, EnemySelection, Program, Quantity, Target, Effect}
  def base, do: definition("BGShockwave", 1, upgrade: upgraded())
  def upgraded, do: definition("BGShockwave+", 2, [])
  def definitions, do: [base(), upgraded()]

  defp definition(key, amount, options) do
    own = Target.relative(:self)
    row = EnemySelection.row(Target.relative(:chosen_enemy))

    Card.new(
      key,
      Quantity.literal(:energy, 2),
      :skill,
      ChooseEnemy.new(
        own,
        :enemy_row,
        Program.sequence([
          Effect.apply_vulnerable(row, Quantity.literal(:vulnerable, 1)),
          Effect.apply_weak(row, Quantity.literal(:weak, amount))
        ])
      ),
      options ++ [rarity: :uncommon, character: :ironclad, destination: :exhaust]
    )
  end
end
