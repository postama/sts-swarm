defmodule Spire.Content.BoardGame.Cards.FlameBarrier do
  @moduledoc "Flame Barrier; imported immediate per-intended-hit damage, fresh printed values pending."
  alias Spire.{Card, Effect, EnemySelection, Program, Quantity, Target}
  def base, do: definition("BGFlame Barrier", 3, upgrade: upgraded())
  def upgraded, do: definition("BGFlame Barrier+", 4, [])
  def definitions, do: [base(), upgraded()]

  defp definition(key, block, options) do
    chosen = Target.relative(:chosen_enemy)

    body =
      Program.sequence([
        Effect.gain_card_block(Target.relative(:self), Quantity.literal(:block, block)),
        Program.each_enemy(
          EnemySelection.all(),
          Program.repeat(
            Quantity.intended_hits(chosen),
            Effect.damage_from(Target.relative(:self), chosen, Quantity.literal(:damage, 1))
          )
        )
      ])

    Card.new(
      key,
      Quantity.literal(:energy, 2),
      :skill,
      body,
      options ++ [rarity: :uncommon, character: :ironclad]
    )
  end
end
