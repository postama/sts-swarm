defmodule Spire.Content.BoardGame.Cards.Heatsinks do
  @moduledoc false
  alias Spire.{Card, CardRef, Deferred, PowerChange, Quantity, Target, Trigger}

  def base,
    do:
      Card.new(
        "BGHeatsinks",
        Quantity.literal(:energy, 1),
        :power,
        Deferred.new(
          Trigger.new(
            :power_played,
            PowerChange.new(
              :apply_power,
              Target.relative(:self),
              Spire.Content.BoardGame.Powers.Heatsinks.definition(),
              Quantity.literal(:count, 2)
            ),
            actor: Target.relative(:self),
            card: CardRef.relative(:source)
          )
        ),
        upgrade: upgraded(),
        rarity: :uncommon,
        character: :defect
      )

  def upgraded,
    do:
      Card.new(
        "BGHeatsinks+",
        Quantity.literal(:energy, 1),
        :power,
        Deferred.new(
          Trigger.new(
            :power_played,
            PowerChange.new(
              :apply_power,
              Target.relative(:self),
              Spire.Content.BoardGame.Powers.Heatsinks.definition(),
              Quantity.literal(:count, 3)
            ),
            actor: Target.relative(:self),
            card: CardRef.relative(:source)
          )
        ),
        rarity: :uncommon,
        character: :defect
      )

  def definitions, do: [base(), upgraded()]
end
