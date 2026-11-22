defmodule Spire.Content.BoardGame.Cards.Cleave do
  @moduledoc "Cleave and upgrade; chosen-row Python/imported text reference, fresh printed check pending."
  alias Spire.{Card, ChooseEnemy, EnemySelection, Program, Quantity, Target}
  def base, do: definition("BGCleave", 2, upgrade: upgraded())
  def upgraded, do: definition("BGCleave+", 3, [])
  def definitions, do: [base(), upgraded()]

  defp definition(key, amount, options) do
    own = Target.relative(:self)
    row = EnemySelection.row(Target.relative(:chosen_enemy))

    Card.new(
      key,
      Quantity.literal(:energy, 1),
      :attack,
      ChooseEnemy.new(
        own,
        :enemy_row,
        Program.hits(own, row, [Quantity.literal(:damage, amount)])
      ),
      options ++ [rarity: :common, character: :ironclad]
    )
  end
end
