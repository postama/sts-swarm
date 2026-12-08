defmodule Spire.Content.BoardGame.Cards.Electrodynamics do
  @moduledoc false
  alias Spire.{Card, Orbs, PowerChange, Program, Quantity, Target}

  def base,
    do:
      Card.new(
        "BGElectrodynamics",
        Quantity.literal(:energy, 2),
        :power,
        Program.sequence([
          PowerChange.new(
            :apply_power,
            Target.relative(:self),
            Spire.Content.BoardGame.Powers.Electro.definition(),
            Quantity.literal(:count, 1)
          ),
          Orbs.channel(Target.relative(:self), :lightning, Quantity.literal(:count, 2))
        ]),
        upgrade: upgraded(),
        rarity: :rare,
        character: :defect
      )

  def upgraded,
    do:
      Card.new(
        "BGElectrodynamics+",
        Quantity.literal(:energy, 2),
        :power,
        Program.sequence([
          PowerChange.new(
            :apply_power,
            Target.relative(:self),
            Spire.Content.BoardGame.Powers.Electro.definition(),
            Quantity.literal(:count, 1)
          ),
          Orbs.channel(Target.relative(:self), :lightning, Quantity.literal(:count, 3))
        ]),
        rarity: :rare,
        character: :defect
      )

  def definitions, do: [base(), upgraded()]
end
