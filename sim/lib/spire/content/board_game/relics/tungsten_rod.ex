defmodule Spire.Content.BoardGame.Relics.TungstenRod do
  @moduledoc false
  alias Spire.{ChoosePlayer, Condition, Effect, Power, Quantity, Relic, Target}

  def definition do
    owner = Target.relative(:self)
    solo = Condition.compare(:eq, Quantity.shared(:player_count), Quantity.literal(:count, 1))
    amount = Quantity.conditional(solo, Quantity.literal(:block, 3), Quantity.literal(:block, 1))

    body =
      ChoosePlayer.new(owner, Effect.gain_block(Target.relative(:chosen_player), amount),
        all: true
      )

    trigger = Relic.die_trigger(owner, [5], body)
    Relic.new("BGTungstenRod", Power.new("BGTungstenRod", [trigger]))
  end
end
