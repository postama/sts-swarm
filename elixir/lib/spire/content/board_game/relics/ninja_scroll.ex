defmodule Spire.Content.BoardGame.Relics.NinjaScroll do
  @moduledoc false
  alias Spire.{Power, Quantity, Relic, Shivs, Target}

  def definition do
    owner = Target.relative(:self)

    body = Shivs.virtual_attacks(owner, Quantity.literal(:count, 2))
    activation = Relic.active(body, max_per_combat: 1)
    Relic.new("BGNinjaScroll", Power.new("BGNinjaScroll", [], active: activation))
  end
end
