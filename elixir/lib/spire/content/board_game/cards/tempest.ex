defmodule Spire.Content.BoardGame.Cards.Tempest do
  @moduledoc false
  alias Spire.{Card, CardCost, Orbs, Quantity, Target}

  def base,
    do:
      Card.new(
        "BGTempest",
        CardCost.x(),
        :skill,
        Orbs.channel(
          Target.relative(:self),
          :lightning,
          Quantity.as(:count, Quantity.played_card(:x_energy))
        ),
        upgrade: upgraded(),
        destination: :exhaust,
        rarity: :uncommon,
        character: :defect
      )

  def upgraded,
    do:
      Card.new(
        "BGTempest+",
        CardCost.x(),
        :skill,
        Orbs.channel(
          Target.relative(:self),
          :lightning,
          Quantity.add(
            Quantity.as(:count, Quantity.played_card(:x_energy)),
            Quantity.literal(:count, 1)
          )
        ),
        destination: :exhaust,
        rarity: :uncommon,
        character: :defect
      )

  def definitions, do: [base(), upgraded()]
end
