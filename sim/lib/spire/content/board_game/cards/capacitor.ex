defmodule Spire.Content.BoardGame.Cards.Capacitor do
  @moduledoc false
  alias Spire.{Card, Orbs, Quantity, Target}

  def base,
    do:
      Card.new(
        "BGCapacitor",
        Quantity.literal(:energy, 1),
        :power,
        Orbs.gain_slots(Target.relative(:self), Quantity.literal(:count, 2)),
        upgrade: upgraded(),
        rarity: :uncommon,
        character: :defect
      )

  def upgraded,
    do:
      Card.new(
        "BGCapacitor+",
        Quantity.literal(:energy, 1),
        :power,
        Orbs.gain_slots(Target.relative(:self), Quantity.literal(:count, 3)),
        rarity: :uncommon,
        character: :defect
      )

  def definitions, do: [base(), upgraded()]
end
