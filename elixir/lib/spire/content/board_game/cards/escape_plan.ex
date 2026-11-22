defmodule Spire.Content.BoardGame.Cards.EscapePlan do
  @moduledoc "Escape Plan and upgrade; Python/imported effect order, fresh printed check pending."
  alias Spire.{Card, CardFilter, DrawBranch, Effect, Program, Quantity, Target}

  def base do
    own = Target.relative(:self)

    body =
      DrawBranch.new(
        own,
        CardFilter.kind(:skill),
        Effect.gain_card_block(own, Quantity.literal(:block, 1))
      )

    Card.new("BGEscapePlan", Quantity.literal(:energy, 0), :skill, body,
      upgrade: upgraded(),
      rarity: :uncommon,
      character: :silent
    )
  end

  def upgraded do
    own = Target.relative(:self)

    body =
      Program.sequence([
        Effect.gain_card_block(own, Quantity.literal(:block, 1)),
        Effect.draw(own, Quantity.literal(:count, 1))
      ])

    Card.new("BGEscapePlan+", Quantity.literal(:energy, 0), :skill, body,
      rarity: :uncommon,
      character: :silent
    )
  end

  def definitions, do: [base(), upgraded()]
end
