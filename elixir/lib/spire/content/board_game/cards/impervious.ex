defmodule Spire.Content.BoardGame.Cards.Impervious do
  @moduledoc "Impervious and upgrade; printed-card verification pending."
  alias Spire.{Card, Effect, Quantity, Target}
  def base, do: definition("BGImpervious", 6, upgrade: upgraded())
  def upgraded, do: definition("BGImpervious+", 8, [])
  def definitions, do: [base(), upgraded()]

  defp definition(key, block, options),
    do:
      Card.new(
        key,
        Quantity.literal(:energy, 2),
        :skill,
        Effect.gain_card_block(Target.relative(:self), Quantity.literal(:block, block)),
        options ++ [destination: :exhaust, rarity: :rare, character: :ironclad]
      )
end
