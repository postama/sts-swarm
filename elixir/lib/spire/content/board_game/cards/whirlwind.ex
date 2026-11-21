defmodule Spire.Content.BoardGame.Cards.Whirlwind do
  @moduledoc "Whirlwind and upgrade (chosen-row targeting); printed-card verification pending."
  alias Spire.{Card, CardCost, ChooseEnemy, EnemySelection, Program, Quantity, Target}
  def base, do: definition("BGWhirlwind", 0, upgrade: upgraded())
  def upgraded, do: definition("BGWhirlwind+", 1, [])
  def definitions, do: [base(), upgraded()]

  defp definition(key, bonus, options) do
    hits =
      Quantity.add(
        Quantity.as(:count, Quantity.played_card(:x_energy)),
        Quantity.literal(:count, bonus)
      )

    Card.new(
      key,
      CardCost.x(),
      :attack,
      ChooseEnemy.new(
        Target.relative(:self),
        :enemy_row,
        Program.hits(
          Target.relative(:self),
          EnemySelection.row(Target.relative(:chosen_enemy)),
          [Quantity.literal(:damage, 1)],
          hits
        )
      ),
      options ++ [rarity: :uncommon, character: :ironclad]
    )
  end
end
