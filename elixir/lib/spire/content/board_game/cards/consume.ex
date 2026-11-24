defmodule Spire.Content.BoardGame.Cards.Consume do
  @moduledoc false
  alias Spire.{Card, PowerChange, Quantity, Target}

  def base,
    do:
      Card.new(
        "BGConsume",
        Quantity.literal(:energy, 2),
        :power,
        PowerChange.new(
          :apply_power,
          Target.relative(:self),
          Spire.Content.BoardGame.Powers.OrbEvoke.definition(),
          Quantity.literal(:count, 1)
        ),
        upgrade: upgraded(),
        rarity: :uncommon,
        character: :defect
      )

  def upgraded,
    do:
      Card.new(
        "BGConsume+",
        Quantity.literal(:energy, 1),
        :power,
        PowerChange.new(
          :apply_power,
          Target.relative(:self),
          Spire.Content.BoardGame.Powers.OrbEvoke.definition(),
          Quantity.literal(:count, 1)
        ),
        rarity: :uncommon,
        character: :defect
      )

  def definitions, do: [base(), upgraded()]
end
