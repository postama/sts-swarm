defmodule Spire.Content.BoardGame.Relics.RedSkull do
  @moduledoc false
  alias Spire.{Effect, Power, Quantity, Relic, Target, Trigger}

  def definition do
    owner = Target.relative(:self)
    body = Effect.gain_strength(owner, Quantity.literal(:strength, 1))
    trigger = Trigger.new(:draw_pile_shuffled, body, actor: owner, max_per_combat: 1)
    Relic.new("BGRed Skull", Power.new("BGRed Skull", [trigger]))
  end
end
