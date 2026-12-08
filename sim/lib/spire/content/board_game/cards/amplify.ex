defmodule Spire.Content.BoardGame.Cards.Amplify do
  @moduledoc false
  alias Spire.{Card, PowerChange, Quantity, Target}

  def base,
    do:
      Card.new(
        "BGAmplify",
        Quantity.literal(:energy, 1),
        :power,
        PowerChange.new(
          :apply_power,
          Target.relative(:self),
          Spire.Content.BoardGame.Powers.Amplify.definition(),
          Quantity.literal(:count, 3)
        ),
        upgrade: upgraded(),
        rarity: :rare,
        character: :defect
      )

  def upgraded,
    do:
      Card.new(
        "BGAmplify+",
        Quantity.literal(:energy, 1),
        :power,
        PowerChange.new(
          :apply_power,
          Target.relative(:self),
          Spire.Content.BoardGame.Powers.Amplify.definition(),
          Quantity.literal(:count, 5)
        ),
        rarity: :rare,
        character: :defect
      )

  def definitions, do: [base(), upgraded()]
end
