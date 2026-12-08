defmodule Spire.Content.BoardGame.Potions.AttackPotion do
  @moduledoc false
  alias Spire.{Potion, PowerChange, Quantity, Target}
  alias Spire.Content.BoardGame.Powers.DoubleAttack

  def definition do
    grant =
      PowerChange.new(
        :apply_power,
        Target.relative(:self),
        DoubleAttack.definition(),
        Quantity.literal(:count, 1)
      )

    Potion.new("BGAttackPotion", body: grant)
  end
end
