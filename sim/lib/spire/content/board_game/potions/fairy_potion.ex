defmodule Spire.Content.BoardGame.Potions.FairyPotion do
  @moduledoc false
  alias Spire.{Potion, Quantity}

  def definition do
    Potion.new("BGFairyPotion", lethal_revival: Quantity.literal(:hp, 2), outside_combat: true)
  end
end
