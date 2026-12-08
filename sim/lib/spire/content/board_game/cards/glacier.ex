defmodule Spire.Content.BoardGame.Cards.Glacier do
  @moduledoc false
  alias Spire.{Card, ChoosePlayer, Effect, Orbs, Program, Quantity, Target}

  def base,
    do:
      Card.new(
        "BGGlacier",
        Quantity.literal(:energy, 2),
        :skill,
        Program.sequence([
          Effect.gain_card_block(Target.relative(:self), Quantity.literal(:block, 2)),
          Orbs.channel(Target.relative(:self), :frost)
        ]),
        upgrade: upgraded(),
        rarity: :uncommon,
        character: :defect
      )

  def upgraded,
    do:
      Card.new(
        "BGGlacier+",
        Quantity.literal(:energy, 2),
        :skill,
        Program.sequence([
          ChoosePlayer.new(
            Target.relative(:self),
            Effect.gain_block(
              Target.relative(:chosen_player),
              Quantity.add(
                Quantity.literal(:block, 3),
                Quantity.resource(Target.relative(:self), :card_block_bonus)
              )
            )
          ),
          Orbs.channel(Target.relative(:self), :frost)
        ]),
        rarity: :uncommon,
        character: :defect
      )

  def definitions, do: [base(), upgraded()]
end
