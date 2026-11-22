defmodule Spire.Content.BoardGame.Cards.SecondWind do
  @moduledoc "Second Wind and upgrade; printed-card verification pending."
  alias Spire.{Card, CardFilter, Effect, Program, Quantity, Target}
  def base, do: definition("BGSecond Wind", 1, upgrade: upgraded())
  def upgraded, do: definition("BGSecond Wind+", 2, [])
  def definitions, do: [base(), upgraded()]

  defp definition(key, per_card, options) do
    own = Target.relative(:self)
    exhausted = Quantity.subtract(Quantity.saved(:count), Quantity.resource(own, :hand_count))

    block =
      Quantity.add(Quantity.literal(:block, per_card), Quantity.resource(own, :card_block_bonus))
      |> Quantity.multiply(exhausted)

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
