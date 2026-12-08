defmodule Spire.Content.BoardGame.Potions.SteroidPotion do
  @moduledoc false
  alias Spire.{Potion, Program, Quantity, Target}

  def definition do
    body = Program.temporary_strength(Target.relative(:self), Quantity.literal(:strength, 1))
    Potion.new("BGSteroidPotion", body: body)
  end
end
