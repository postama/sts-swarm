defmodule Spire.Content.BoardGame.Cards.LegSweep do
  @moduledoc "Leg Sweep and upgrade; printed-card verification pending."
  alias Spire.{Card, Effect, Program, Quantity, Target}
  def base, do: definition("BGLegSweep", 3, upgrade: upgraded())
  def upgraded, do: definition("BGLegSweep+", 4, [])
  def definitions, do: [base(), upgraded()]

  defp definition(key, block, options) do
    Card.new(
      key,
      Quantity.literal(:energy, 2),
      :skill,
      Program.sequence([
        Effect.gain_card_block(Target.relative(:self), Quantity.literal(:block, block)),
        Effect.apply_weak(Target.relative(:target), Quantity.literal(:weak, 1))
      ]),
      options ++ [target: :enemy, rarity: :uncommon, character: :silent]
    )
  end
end
