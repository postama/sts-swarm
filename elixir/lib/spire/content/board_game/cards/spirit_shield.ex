defmodule Spire.Content.BoardGame.Cards.SpiritShield do
  @moduledoc "Spirit Shield and upgrade; printed-card verification pending."
  alias Spire.{Card, Effect, Program, Quantity, Target}
  def base, do: definition("BGSpiritShield", :exhaust, upgrade: upgraded())
  def upgraded, do: definition("BGSpiritShield+", :discard, [])
  def definitions, do: [base(), upgraded()]

  defp definition(key, destination, options) do
    own = Target.relative(:self)

    body =
      Program.repeat(
        Quantity.resource(own, :hand_count),
        Effect.gain_card_block(own, Quantity.literal(:block, 1))
      )

    Card.new(
      key,
      Quantity.literal(:energy, 2),
      :skill,
      body,
      options ++ [destination: destination, rarity: :rare, character: :watcher]
    )
  end
end
