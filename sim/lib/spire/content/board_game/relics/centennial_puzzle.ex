defmodule Spire.Content.BoardGame.Relics.CentennialPuzzle do
  @moduledoc false
  alias Spire.{Condition, Effect, Power, Quantity, Relic, Target}

  def definition do
    owner = Target.relative(:self)

    body = Effect.draw(owner, Quantity.literal(:count, 3))

    condition =
      Condition.compare(:gt, Quantity.combat_stat(owner, :hp_lost), Quantity.literal(:hp, 0))

    activation = Relic.active(body, max_per_combat: 1, condition: condition)
    Relic.new("BGCentennialPuzzle", Power.new("BGCentennialPuzzle", [], active: activation))
  end
end
