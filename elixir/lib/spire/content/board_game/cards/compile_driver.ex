defmodule Spire.Content.BoardGame.Cards.CompileDriver do
  @moduledoc false
  alias Spire.{Card, Effect, Program, Quantity, Target}

  def base,
    do:
      Card.new(
        "BGCompileDriver",
        Quantity.literal(:energy, 1),
        :attack,
        Program.sequence([
          Program.hits(Target.relative(:self), [Target.relative(:target)], [
            Quantity.literal(:damage, 1)
          ]),
          Effect.draw(
            Target.relative(:self),
            Quantity.resource(Target.relative(:self), :orb_type_count)
          )
        ]),
        upgrade: upgraded(),
        target: :enemy,
        rarity: :common,
        character: :defect
      )

  def upgraded,
    do:
      Card.new(
        "BGCompileDriver+",
        Quantity.literal(:energy, 1),
        :attack,
        Program.sequence([
          Program.hits(Target.relative(:self), [Target.relative(:target)], [
            Quantity.literal(:damage, 2)
          ]),
          Effect.draw(
            Target.relative(:self),
            Quantity.resource(Target.relative(:self), :orb_type_count)
          )
        ]),
        target: :enemy,
        rarity: :common,
        character: :defect
      )

  def definitions, do: [base(), upgraded()]
end
