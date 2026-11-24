defmodule Spire.Content.BoardGame.Cards.SteamBarrier do
  @moduledoc false
  alias Spire.{Card, CardEconomy, Effect, Quantity, Target}

  def base,
    do:
      Card.new(
        "BGSteamBarrier",
        Quantity.literal(:energy, 0),
        :skill,
        CardEconomy.on_top_cost(
          Target.relative(:self),
          Quantity.literal(:energy, 0),
          Effect.gain_card_block(Target.relative(:self), Quantity.literal(:block, 2)),
          Effect.gain_card_block(Target.relative(:self), Quantity.literal(:block, 1))
        ),
        upgrade: upgraded(),
        rarity: :common,
        character: :defect
      )

  def upgraded,
    do:
      Card.new(
        "BGSteamBarrier+",
        Quantity.literal(:energy, 0),
        :skill,
        CardEconomy.on_top_cost(
          Target.relative(:self),
          Quantity.literal(:energy, 0),
          Effect.gain_card_block(Target.relative(:self), Quantity.literal(:block, 3)),
          Effect.gain_card_block(Target.relative(:self), Quantity.literal(:block, 2))
        ),
        rarity: :common,
        character: :defect
      )

  def definitions, do: [base(), upgraded()]
end
