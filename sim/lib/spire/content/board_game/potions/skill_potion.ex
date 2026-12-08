defmodule Spire.Content.BoardGame.Potions.SkillPotion do
  @moduledoc false
  alias Spire.{Potion, PowerChange, Quantity, Target}
  alias Spire.Content.BoardGame.Powers.Burst

  def definition do
    grant =
      PowerChange.new(
        :apply_power,
        Target.relative(:self),
        Burst.definition(),
        Quantity.literal(:count, 1)
      )

    Potion.new("BGSkillPotion", body: grant)
  end
end
