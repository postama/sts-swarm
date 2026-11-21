defmodule Spire.Content.BoardGame.Cards.DaggerSpray do
  @moduledoc """
  Dagger Spray and upgrade; Python cards/dagger_spray.py and recorded printed row correction
  to pinned BGGreen/BGDaggerSpray.java at 6001b5c26cca103085d9cf36eb44b5f405c52cb9.
  New independent printed-card inspection remains pending.
  """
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
