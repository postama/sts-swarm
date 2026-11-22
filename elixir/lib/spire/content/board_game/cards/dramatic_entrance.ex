defmodule Spire.Content.BoardGame.Cards.DramaticEntrance do
  @moduledoc "Dramatic Entrance; recorded printed row correction and imported first-round bonus; fresh printed check pending."
  alias Spire.{Card, ChooseEnemy, Condition, EnemySelection, Program, Quantity, Target}
  def base, do: definition("BGDramatic Entrance", 1, upgrade: upgraded())
  def upgraded, do: definition("BGDramatic Entrance+", 3, [])
  def definitions, do: [base(), upgraded()]

  defp definition(key, bonus, options) do
    own = Target.relative(:self)

    first_round =
      Condition.compare(
        :eq,
        Quantity.combat_stat(own, :rounds_started),
        Quantity.literal(:count, 1)
      )

    amount =
      Quantity.add(
        Quantity.literal(:damage, 2),
        Quantity.conditional(
          first_round,
          Quantity.literal(:damage, bonus),
          Quantity.literal(:damage, 0)
        )
      )

    body =
      ChooseEnemy.new(
        own,
        :enemy_row,
        Program.hits(own, EnemySelection.row(Target.relative(:chosen_enemy)), [amount])
      )

    Card.new(
      key,
      Quantity.literal(:energy, 0),
      :attack,
      body,
      options ++ [destination: :exhaust, rarity: :uncommon]
    )
  end
end
