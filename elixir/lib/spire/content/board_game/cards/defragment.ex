defmodule Spire.Content.BoardGame.Cards.Defragment do
  @moduledoc false
  alias Spire.{Card, PowerChange, Quantity, Target}

  def base,
    do:
      Card.new(
        "BGDefragment",
        Quantity.literal(:energy, 3),
        :power,
        PowerChange.new(
          :apply_power,
          Target.relative(:self),
          Spire.Content.BoardGame.Powers.OrbEndOfTurn.definition(),
          Quantity.literal(:count, 1)
        ),
        upgrade: upgraded(),
        rarity: :rare,
        character: :defect,
        ethereal: true
      )

  def upgraded,
    do:
      Card.new(
        "BGDefragment+",
        Quantity.literal(:energy, 3),
        :power,
        PowerChange.new(
          :apply_power,
          Target.relative(:self),
          Spire.Content.BoardGame.Powers.OrbEndOfTurn.definition(),
          Quantity.literal(:count, 1)
        ),
        rarity: :rare,
        character: :defect
      )

  def definitions, do: [base(), upgraded()]
end
