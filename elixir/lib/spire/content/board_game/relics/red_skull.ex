defmodule Spire.Content.BoardGame.Relics.RedSkull do
  @moduledoc false
  alias Spire.{Condition, Effect, Power, Quantity, Relic, Target}

  def definition do
    owner = Target.relative(:self)
    body = Effect.gain_strength(owner, Quantity.literal(:strength, 1))

    condition =
      Condition.compare(:gt, Quantity.combat_stat(owner, :shuffles), Quantity.literal(:count, 0))

    activation = Relic.active(body, max_per_combat: 1, condition: condition)
    Relic.new("BGRed Skull", Power.new("BGRed Skull", [], active: activation))
  end
end
