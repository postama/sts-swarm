defmodule Spire.Content.BoardGame.Cards.Blur do
  @moduledoc "Blur and upgrade; printed-card verification pending."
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
        Effect.gain_card_block(own, Quantity.literal(:block, block)),
        Program.conditional(discarded, Effect.gain_card_block(own, Quantity.literal(:block, 1)))
      ]),
      options ++ [rarity: :uncommon, character: :silent]
    )
  end
end
