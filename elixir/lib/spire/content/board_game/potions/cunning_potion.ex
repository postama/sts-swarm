defmodule Spire.Content.BoardGame.Potions.CunningPotion do
  @moduledoc false
  alias Spire.{Potion, Quantity, Shivs, Target}

  def definition do
    body = Shivs.virtual_attacks(Target.relative(:self), Quantity.literal(:count, 3))
    Potion.new("BGCunningPotion", body: body)
  end
end
