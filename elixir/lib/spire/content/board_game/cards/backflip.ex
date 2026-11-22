defmodule Spire.Content.BoardGame.Cards.Backflip do
  @moduledoc "Backflip and upgrade; printed-card verification pending."
  alias Spire.{Card, Effect, Program, Quantity, Target}
  def base, do: definition("BGBackflip", 1, upgrade: upgraded())
  def upgraded, do: definition("BGBackflip+", 2, [])
  def definitions, do: [base(), upgraded()]

  defp definition(key, block, options) do
    own = Target.relative(:self)

    Card.new(
      key,
      Quantity.literal(:energy, 1),
      :skill,
      Program.sequence([
        Effect.gain_card_block(own, Quantity.literal(:block, block)),
        Effect.draw(own, Quantity.literal(:count, 2))
      ]),
      options ++ [rarity: :common, character: :silent]
    )
  end
end
