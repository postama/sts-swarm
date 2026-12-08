defmodule Spire.Content.BoardGame.Cards.CoreSurge do
  @moduledoc false
  alias Spire.{Card, ChoosePlayer, Effect, Program, Quantity, Target}

  def base,
    do:
      Card.new(
        "BGCoreSurge",
        Quantity.literal(:energy, 1),
        :attack,
        Program.sequence([
          ChoosePlayer.new(
            Target.relative(:self),
            Program.sequence([
              Effect.remove_weak(
                Target.relative(:chosen_player),
                Quantity.resource(Target.relative(:chosen_player), :weak)
              ),
              Effect.remove_vulnerable(
                Target.relative(:chosen_player),
                Quantity.resource(Target.relative(:chosen_player), :vulnerable)
              )
            ])
          ),
          Program.hits(Target.relative(:self), [Target.relative(:target)], [
            Quantity.literal(:damage, 3)
          ])
        ]),
        upgrade: upgraded(),
        target: :enemy,
        retain: true,
        rarity: :rare,
        character: :defect
      )

  def upgraded,
    do:
      Card.new(
        "BGCoreSurge+",
        Quantity.literal(:energy, 1),
        :attack,
        Program.sequence([
          ChoosePlayer.new(
            Target.relative(:self),
            Program.sequence([
              Effect.remove_weak(
                Target.relative(:chosen_player),
                Quantity.resource(Target.relative(:chosen_player), :weak)
              ),
              Effect.remove_vulnerable(
                Target.relative(:chosen_player),
                Quantity.resource(Target.relative(:chosen_player), :vulnerable)
              )
            ]),
            all: true
          ),
          Program.hits(Target.relative(:self), [Target.relative(:target)], [
            Quantity.literal(:damage, 4)
          ])
        ]),
        target: :enemy,
        retain: true,
        rarity: :rare,
        character: :defect
      )

  def definitions, do: [base(), upgraded()]
end
