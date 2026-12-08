defmodule Spire.Content.BoardGame.Cards.GoForTheEyes do
  @moduledoc false
  alias Spire.{Card, Condition, Effect, Program, Quantity, Target}

  def base,
    do:
      Card.new(
        "BGGoForTheEyes",
        Quantity.literal(:energy, 0),
        :attack,
        Program.sequence([
          Program.hits(Target.relative(:self), [Target.relative(:target)], [
            Quantity.literal(:damage, 1)
          ]),
          Program.conditional(
            Condition.all([
              Condition.die_rolled(),
              Condition.compare(:gte, Quantity.shared(:die_face), Quantity.literal(:die_face, 4))
            ]),
            Effect.apply_weak(Target.relative(:target), Quantity.literal(:weak, 1))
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
        "BGGoForTheEyes+",
        Quantity.literal(:energy, 0),
        :attack,
        Program.sequence([
          Program.hits(Target.relative(:self), [Target.relative(:target)], [
            Quantity.literal(:damage, 1)
          ]),
          Effect.apply_weak(Target.relative(:target), Quantity.literal(:weak, 1))
        ]),
        target: :enemy,
        rarity: :common,
        character: :defect
      )

  def definitions, do: [base(), upgraded()]
end
