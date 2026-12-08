defmodule Spire.Content.BoardGame.Relics.SelfFormingClay do
  @moduledoc false
  alias Spire.{Condition, Effect, Power, Quantity, Relic, Target}

  def definition do
    owner = Target.relative(:self)

    body = Effect.gain_block(owner, Quantity.literal(:block, 3))

    condition =
      Condition.compare(:gt, Quantity.combat_stat(owner, :hp_lost), Quantity.literal(:hp, 0))

    activation = Relic.active(body, max_per_combat: 1, condition: condition)
    Relic.new("BGSelf Forming Clay", Power.new("BGSelf Forming Clay", [], active: activation))
  end
end
