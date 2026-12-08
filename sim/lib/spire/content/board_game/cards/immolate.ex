defmodule Spire.Content.BoardGame.Cards.Immolate do
  @moduledoc "Immolate and upgrade with a chosen row and two physical Dazes."
  alias Spire.{Card, CardSupply, ChooseEnemy, EnemySelection, Program, Quantity, Target}
  alias Spire.Content.BoardGame.Cards.Dazed
  def base, do: definition("BGImmolate", 5, upgrade: upgraded())
  def upgraded, do: definition("BGImmolate+", 7, [])
  def definitions, do: [base(), upgraded()]

  defp definition(key, damage, options) do
    own = Target.relative(:self)
    row = EnemySelection.row(Target.relative(:chosen_enemy))

    Card.new(
      key,
      Quantity.literal(:energy, 2),
      :attack,
      Program.sequence([
        ChooseEnemy.new(
          own,
          :enemy_row,
          Program.hits(own, row, [Quantity.literal(:damage, damage)])
        ),
        CardSupply.new(own, Dazed.base(), Quantity.literal(:count, 2))
      ]),
      options ++ [rarity: :rare, character: :ironclad]
    )
  end
end
