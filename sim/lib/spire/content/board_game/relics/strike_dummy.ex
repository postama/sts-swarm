defmodule Spire.Content.BoardGame.Relics.StrikeDummy do
  @moduledoc false
  alias Spire.{CardBonus, CardFilter, Power, Quantity, Relic}

  def definition do
    bonus = CardBonus.new(CardFilter.tag(:starter_strike), Quantity.literal(:damage, 1))
    Relic.new("BGStrikeDummy", Power.new("BGStrikeDummy", [], card_bonuses: [bonus]))
  end
end
