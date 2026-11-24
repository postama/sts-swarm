defmodule Spire.Content.BoardGame.Cards.Sunder do
  @moduledoc false
  alias Spire.{Card, DefeatBonus, Effect, Quantity, Target}

  def base,
    do:
      Card.new(
        "BGSunder",
        Quantity.literal(:energy, 3),
        :attack,
        DefeatBonus.new(
          Target.relative(:self),
          Target.relative(:target),
          Quantity.literal(:damage, 5),
          Effect.gain_energy(Target.relative(:self), Quantity.literal(:energy, 3))
        ),
        upgrade: upgraded(),
        target: :enemy,
        rarity: :uncommon,
        character: :defect
      )

  def upgraded,
    do:
      Card.new(
        "BGSunder+",
        Quantity.literal(:energy, 3),
        :attack,
        DefeatBonus.new(
          Target.relative(:self),
          Target.relative(:target),
          Quantity.literal(:damage, 7),
          Effect.gain_energy(Target.relative(:self), Quantity.literal(:energy, 3))
        ),
        target: :enemy,
        rarity: :uncommon,
        character: :defect
      )

  def definitions, do: [base(), upgraded()]
end
