defmodule Spire.Content.BoardGame.Cards.Sentinel do
  @moduledoc """
  Solo Sentinel and upgrade. Secondary sources: Python sentinel.py and
  pinned cards/BGRed/BGSentinel.java at 6001b5c26cca103085d9cf36eb44b5f405c52cb9.
  Printed-card verification is pending. Any-player Block selection is unported.
  """
  alias Spire.{Card, Effect, Quantity, Target, Trigger}

  def base, do: definition("BGSentinel", 2, 2, upgrade: upgraded())
  def upgraded, do: definition("BGSentinel+", 3, 3, [])
  def definitions, do: [base(), upgraded()]

  defp definition(key, block, energy, options) do
    own = Target.relative(:self)

    Card.new(
      key,
      Quantity.literal(:energy, 1),
      :skill,
      Effect.gain_block(own, Quantity.literal(:block, block)),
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
