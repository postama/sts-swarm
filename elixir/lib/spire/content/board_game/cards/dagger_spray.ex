defmodule Spire.Content.BoardGame.Cards.DaggerSpray do
  @moduledoc "Dagger Spray and upgrade (chosen-row targeting); printed-card verification pending."
  alias Spire.{Card, ChooseEnemy, EnemySelection, Program, Quantity, Target}
  def base, do: definition("BGDaggerSpray", 2, upgrade: upgraded())
  def upgraded, do: definition("BGDaggerSpray+", 3, [])
  def definitions, do: [base(), upgraded()]

  defp definition(key, hits, options) do
    own = Target.relative(:self)

    Card.new(
      key,
      Quantity.literal(:energy, 1),
      :attack,
      ChooseEnemy.new(
        own,
        :enemy_row,
        Program.hits(
          own,
          EnemySelection.row(Target.relative(:chosen_enemy)),
          [Quantity.literal(:damage, 1)],
          Quantity.literal(:count, hits)
        )
      ),
      options ++ [rarity: :common, character: :silent]
    )
  end
end
