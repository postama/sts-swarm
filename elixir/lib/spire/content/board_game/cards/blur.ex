defmodule Spire.Content.BoardGame.Cards.Blur do
  @moduledoc """
  Blur and upgrade; pinned BGGreen/BGBlur.java and actions/BGGainBlockIfDiscardAction.java
  at 6001b5c26cca103085d9cf36eb44b5f405c52cb9 and Python cards/blur.py.
  Independent printed checks remain pending.
  """
  alias Spire.{Card, Condition, Effect, Program, Quantity, Target}
  def base, do: definition("BGBlur", 2, upgrade: upgraded())
  def upgraded, do: definition("BGBlur+", 3, [])
  def definitions, do: [base(), upgraded()]

  defp definition(key, block, options) do
    own = Target.relative(:self)

    discarded =
      Condition.compare(
        :gt,
        Quantity.turn_stat(own, :manual_discards),
        Quantity.literal(:count, 0)
      )

    Card.new(
      key,
      Quantity.literal(:energy, 1),
      :skill,
      Program.sequence([
        Effect.gain_block(own, Quantity.literal(:block, block)),
        Program.conditional(discarded, Effect.gain_block(own, Quantity.literal(:block, 1)))
      ]),
      options ++ [rarity: :uncommon, character: :silent]
    )
  end
end
