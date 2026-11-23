defmodule Spire.Content.BoardGame.Cards.Sentinel do
  @moduledoc "Sentinel and upgrade with a selected Block recipient; printed-card verification pending."
  alias Spire.{Card, ChoosePlayer, Effect, Quantity, Target, Trigger}

  def base, do: definition("BGSentinel", 2, 2, upgrade: upgraded())
  def upgraded, do: definition("BGSentinel+", 3, 3, [])
  def definitions, do: [base(), upgraded()]

  defp definition(key, block, energy, options) do
    own = Target.relative(:self)

    Card.new(
      key,
      Quantity.literal(:energy, 1),
      :skill,
      ChoosePlayer.new(
        own,
        Effect.gain_block(
          Target.relative(:chosen_player),
          Quantity.add(Quantity.literal(:block, block), Quantity.resource(own, :card_block_bonus))
        ),
        auto_single: true
      ),
      options ++
        [
          rarity: :uncommon,
          character: :ironclad,
          intrinsic: [
            Trigger.new(
              :card_exhausted,
              Effect.gain_energy(own, Quantity.literal(:energy, energy))
            )
          ]
        ]
    )
  end
end
