defmodule Spire.Content.BoardGame.Cards.Consecrate do
  @moduledoc "Consecrate and upgrade; chosen-row Python/imported text reference, fresh printed check pending."
  alias Spire.{Card, ChooseEnemy, EnemySelection, Program, Quantity, Target}
  def base, do: definition("BGConsecrate", 1, upgrade: upgraded())
  def upgraded, do: definition("BGConsecrate+", 2, [])
  def definitions, do: [base(), upgraded()]

  defp definition(key, amount, options) do
    own = Target.relative(:self)
    row = EnemySelection.row(Target.relative(:chosen_enemy))

    Card.new(
      key,
      Quantity.literal(:energy, 0),
      :attack,
      ChooseEnemy.new(
        own,
        :enemy_row,
        Program.hits(own, row, [Quantity.literal(:damage, amount)])
      ),
      options ++ [rarity: :common, character: :watcher]
    )
  end
end
