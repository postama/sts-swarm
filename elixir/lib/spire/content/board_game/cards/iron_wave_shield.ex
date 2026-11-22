defmodule Spire.Content.BoardGame.Cards.IronWaveShield do
  @moduledoc "Iron Wave Shield printed option; not independently playable; Python/imported text, printed check pending."
  alias Spire.{Card, Effect, Program, Quantity, Target}

  def base do
    own = Target.relative(:self)

    Card.new(
      "BGIronWaveShield",
      Quantity.literal(:energy, 0),
      :status,
      Program.sequence([
        Program.hits(own, [Target.relative(:target)], [Quantity.literal(:damage, 1)]),
        Effect.gain_card_block(own, Quantity.literal(:block, 2))
      ]),
      playable: false,
      target: :enemy,
      rarity: :special,
      character: :ironclad
    )
  end

  def definitions, do: [base()]
end
