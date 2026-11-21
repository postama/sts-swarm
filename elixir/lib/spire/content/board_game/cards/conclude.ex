defmodule Spire.Content.BoardGame.Cards.Conclude do
  @moduledoc "Conclude and upgrade (chosen-row targeting); printed-card verification pending."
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
