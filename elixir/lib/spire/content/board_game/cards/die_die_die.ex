defmodule Spire.Content.BoardGame.Cards.DieDieDie do
  @moduledoc "DieDieDie and upgrade; chosen-row Python/imported text reference, fresh printed check pending."
  alias Spire.{Card, ChooseEnemy, EnemySelection, Program, Quantity, Target}
  def base, do: definition("BGDieDieDie", 3, upgrade: upgraded())
  def upgraded, do: definition("BGDieDieDie+", 4, [])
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
      options ++ [rarity: :rare, character: :silent, destination: :exhaust]
    )
  end
end
