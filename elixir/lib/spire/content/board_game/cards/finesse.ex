defmodule Spire.Content.BoardGame.Cards.Finesse do
  @moduledoc "Finesse and upgrade; printed-card verification pending."
  alias Spire.{Card, Effect, Program, Quantity, Target}
  def base, do: definition("BGFinesse", :exhaust, upgrade: upgraded())
  def upgraded, do: definition("BGFinesse+", :discard, [])
  def definitions, do: [base(), upgraded()]

  defp definition(key, destination, options) do
    own = Target.relative(:self)

    Card.new(
      key,
      Quantity.literal(:energy, 0),
      :skill,
      Program.sequence([
        Effect.gain_card_block(own, Quantity.literal(:block, 1)),
        Effect.draw(own, Quantity.literal(:count, 1))
      ]),
      options ++ [destination: destination, rarity: :uncommon]
    )
  end
end
