defmodule Spire.Content.BoardGame.Cards.PiercingWail do
  @moduledoc "PiercingWail and upgrade; Python/imported text reference, fresh printed check pending."
  alias Spire.{Card, Quantity, Target, ChooseEnemy, Effect, EnemySelection, Program}
  def base, do: definition("BGPiercingWail", 1, upgrade: upgraded())
  def upgraded, do: definition("BGPiercingWail+", 3, [])
  def definitions, do: [base(), upgraded()]

  defp definition(key, amount, options) do
    own = Target.relative(:self)

    Card.new(
      key,
      Quantity.literal(:energy, 1),
      :skill,
      Program.sequence([
        Effect.gain_card_block(own, Quantity.literal(:block, amount)),
        ChooseEnemy.new(
          own,
          :enemy_row,
          Effect.apply_weak(
            EnemySelection.row(Target.relative(:chosen_enemy)),
            Quantity.literal(:weak, 1)
          )
        )
      ]),
      options ++ [destination: :exhaust, rarity: :uncommon, character: :silent]
    )
  end
end
