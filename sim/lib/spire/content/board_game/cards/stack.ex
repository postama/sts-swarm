defmodule Spire.Content.BoardGame.Cards.Stack do
  @moduledoc false
  alias Spire.{Card, ChoosePlayer, Effect, Quantity, Target}

  def base,
    do:
      Card.new(
        "BGStack",
        Quantity.literal(:energy, 1),
        :skill,
        ChoosePlayer.new(
          Target.relative(:self),
          Effect.gain_block(
            Target.relative(:chosen_player),
            Quantity.add(
              Quantity.as(:block, Quantity.resource(Target.relative(:self), :orb_count)),
              Quantity.resource(Target.relative(:self), :card_block_bonus)
            )
          )
        ),
        upgrade: upgraded(),
        rarity: :uncommon,
        character: :defect
      )

  def upgraded,
    do:
      Card.new(
        "BGStack+",
        Quantity.literal(:energy, 1),
        :skill,
        ChoosePlayer.new(
          Target.relative(:self),
          Effect.gain_block(
            Target.relative(:chosen_player),
            Quantity.add(
              Quantity.add(
                Quantity.as(:block, Quantity.resource(Target.relative(:self), :orb_count)),
                Quantity.literal(:block, 1)
              ),
              Quantity.resource(Target.relative(:self), :card_block_bonus)
            )
          )
        ),
        rarity: :uncommon,
        character: :defect
      )

  def definitions, do: [base(), upgraded()]
end
