defmodule Spire.Content.BoardGame.Cards.CalculatedGamble do
  @moduledoc "Calculated Gamble and upgrade; printed-card verification pending."
  alias Spire.{Card, Effect, Program, Quantity, Target}
  def base, do: definition("BGCalculatedGamble", :exhaust, upgrade: upgraded())
  def upgraded, do: definition("BGCalculatedGamble+", :discard, [])
  def definitions, do: [base(), upgraded()]

  defp definition(key, destination, options) do
    own = Target.relative(:self)

    Card.new(
      key,
      Quantity.literal(:energy, 0),
      :skill,
      Program.snapshot(
        Quantity.resource(own, :hand_count),
        Program.sequence([
          Program.transfer_all(own, :hand, :discard, :manual_discard),
          Effect.draw(own, Quantity.saved(:count))
        ])
      ),
      options ++ [destination: destination, rarity: :uncommon, character: :silent]
    )
  end
end
