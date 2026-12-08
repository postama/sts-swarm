defmodule Spire.Content.BoardGame.Cards.ClawScaling do
  @moduledoc false
  alias Spire.{Card, PowerChange, Program, Quantity, Target}

  def base,
    do:
      Card.new(
        "BGClaw2",
        Quantity.literal(:energy, 0),
        :attack,
        Program.sequence([
          Program.hits(Target.relative(:self), [Target.relative(:target)], [
            Quantity.literal(:damage, 1)
          ]),
          PowerChange.new(
            :apply_power,
            Target.relative(:self),
            Spire.Content.BoardGame.Powers.ClawScaling.definition(),
            Quantity.literal(:count, 1)
          )
        ]),
        upgrade: upgraded(),
        target: :enemy,
        tags: [:claw_2],
        rarity: :common,
        character: :defect
      )

  def upgraded,
    do:
      Card.new(
        "BGClaw2+",
        Quantity.literal(:energy, 0),
        :attack,
        Program.sequence([
          Program.hits(Target.relative(:self), [Target.relative(:target)], [
            Quantity.literal(:damage, 2)
          ]),
          PowerChange.new(
            :apply_power,
            Target.relative(:self),
            Spire.Content.BoardGame.Powers.ClawScaling.definition(),
            Quantity.literal(:count, 1)
          )
        ]),
        target: :enemy,
        tags: [:claw_2],
        rarity: :common,
        character: :defect
      )

  def definitions, do: [base(), upgraded()]
end
