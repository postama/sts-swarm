defmodule Spire.Content.BoardGame.Cards.CripplingCloud do
  @moduledoc """
  Crippling Cloud and upgrade; Python cards/crippling_cloud.py and the recorded printed
  row correction to BGGreen/BGCripplingCloud.java at
  6001b5c26cca103085d9cf36eb44b5f405c52cb9. Fresh printed checks remain pending.
  """
  alias Spire.{Card, ChooseEnemy, EnemyEffect, EnemySelection, Program, Quantity, Target}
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
          EnemyEffect.new(row, :apply_poison, Quantity.literal(:poison, poison)),
          EnemyEffect.new(row, :apply_weak, Quantity.literal(:weak, 1))
        ])
      ),
      options ++ [destination: :exhaust, rarity: :uncommon, character: :silent]
    )
  end
end
