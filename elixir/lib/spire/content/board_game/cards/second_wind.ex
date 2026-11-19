defmodule Spire.Content.BoardGame.Cards.SecondWind do
  @moduledoc """
  Second Wind and upgrade; pinned BGRed/BGSecondWind.java at
  6001b5c26cca103085d9cf36eb44b5f405c52cb9 and Python cards/second_wind.py.
  Printed checks and delegated Java action inspection remain pending.
  """
  alias Spire.{Card, CardFilter, Effect, Program, Quantity, Target}
  def base, do: definition("BGSecond Wind", 1, upgrade: upgraded())
  def upgraded, do: definition("BGSecond Wind+", 2, [])
  def definitions, do: [base(), upgraded()]

  defp definition(key, per_card, options) do
    own = Target.relative(:self)
    exhausted = Quantity.subtract(Quantity.saved(:count), Quantity.resource(own, :hand_count))
    block = Quantity.as(:block, exhausted) |> Quantity.scale(per_card)

    Card.new(
      key,
      Quantity.literal(:energy, 1),
      :skill,
      Program.snapshot(
        Quantity.resource(own, :hand_count),
        Program.sequence([
          Program.transfer_all(own, :hand, :exhaust, :effect,
            filter: CardFilter.negate(CardFilter.kind(:attack))
          ),
          Effect.gain_block(own, block)
        ])
      ),
      options ++ [rarity: :uncommon, character: :ironclad]
    )
  end
end
