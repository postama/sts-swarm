defmodule Spire.Content.BoardGame.Cards.Conclude do
  @moduledoc """
  Conclude and upgrade; Python cards/conclude.py and recorded printed row correction
  to pinned BGPurple/BGConclude.java at 6001b5c26cca103085d9cf36eb44b5f405c52cb9.
  The Java mod hits every row; new independent physical-card inspection remains pending.
  """
  alias Spire.{Card, ChooseEnemy, EnemySelection, PowerChange, Program, Quantity, Target}
  alias Spire.Content.BoardGame.Powers.Conclusion
  def base, do: definition("BGConclude", 2, upgrade: upgraded())
  def upgraded, do: definition("BGConclude+", 3, [])
  def definitions, do: [base(), upgraded()]

  defp definition(key, hits, options) do
    own = Target.relative(:self)

    Card.new(
      key,
      Quantity.literal(:energy, 1),
      :attack,
      Program.sequence([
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
        PowerChange.new(:apply_power, own, Conclusion.definition(), Quantity.literal(:count, 1))
      ]),
      options ++ [rarity: :uncommon, character: :watcher]
    )
  end
end
