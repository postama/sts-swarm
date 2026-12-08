defmodule Spire.Content.BoardGame.Relics.RingOfTheSerpent do
  @moduledoc false
  alias Spire.{Effect, Power, Quantity, Relic, Target, Trigger}

  def definition do
    owner = Target.relative(:self)

    trigger =
      Trigger.new(:turn_start, Effect.draw(owner, Quantity.literal(:count, 1)), actor: owner)

    Relic.new("BGRing of the Serpent", Power.new("BGRing of the Serpent", [trigger]))
  end
end
