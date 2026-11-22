defmodule Spire.Content.BoardGame.Cards.ShrugItOff do
  @moduledoc "Shrug it Off and upgrade; printed-card verification pending."
  alias Spire.{Card, Effect, Program, Quantity, Target}
  def base, do: definition("BGShrug It Off", 2, upgrade: upgraded())
  def upgraded, do: definition("BGShrug It Off+", 3, [])
  def definitions, do: [base(), upgraded()]

  defp definition(key, block, options) do
    own = Target.relative(:self)

    Card.new(
      key,
      Quantity.literal(:energy, 1),
      :skill,
      Program.sequence([
        Effect.gain_card_block(own, Quantity.literal(:block, block)),
        Effect.draw(own, Quantity.literal(:count, 1))
      ]),
      options ++ [rarity: :common, character: :ironclad]
    )
  end
end
