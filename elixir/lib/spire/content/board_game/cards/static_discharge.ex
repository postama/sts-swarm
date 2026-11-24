defmodule Spire.Content.BoardGame.Cards.StaticDischarge do
  @moduledoc false
  alias Spire.{Card, PowerChange, Quantity, Target}

  def base,
    do:
      Card.new(
        "BGStaticDischarge",
        Quantity.literal(:energy, 2),
        :power,
        PowerChange.new(
          :apply_power,
          Target.relative(:self),
          Spire.Content.BoardGame.Powers.StaticDischarge.definition(),
          Quantity.literal(:count, 1)
        ),
        upgrade: upgraded(),
        rarity: :rare,
        character: :defect
      )

  def upgraded,
    do:
      Card.new(
        "BGStaticDischarge+",
        Quantity.literal(:energy, 2),
        :power,
        PowerChange.new(
          :apply_power,
          Target.relative(:self),
          Spire.Content.BoardGame.Powers.StaticDischarge.definition(),
          Quantity.literal(:count, 2)
        ),
        rarity: :rare,
        character: :defect
      )

  def definitions, do: [base(), upgraded()]
end
