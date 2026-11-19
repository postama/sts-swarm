defmodule Spire.Content.BoardGame.Cards.CalculatedGamble do
  @moduledoc """
  Calculated Gamble and upgrade; pinned BGGreen/BGCalculatedGamble.java at
  6001b5c26cca103085d9cf36eb44b5f405c52cb9 and Python cards/calculated_gamble.py.
  Printed checks and delegated Java action inspection remain pending.
  """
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
