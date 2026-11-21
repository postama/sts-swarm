defmodule Spire.Content.BoardGame.Cards.LegSweep do
  @moduledoc """
  Leg Sweep and upgrade; Python cards/leg_sweep.py and pinned BGGreen/BGLegSweep.java
  at 6001b5c26cca103085d9cf36eb44b5f405c52cb9. Fresh printed checks remain pending.
  """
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
        Effect.gain_block(Target.relative(:self), Quantity.literal(:block, block)),
        Effect.apply_weak(Target.relative(:target), Quantity.literal(:weak, 1))
      ]),
      options ++ [target: :enemy, rarity: :uncommon, character: :silent]
    )
  end
end
