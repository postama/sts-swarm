defmodule Spire.Content.BoardGame.Relics.DeadBranch do
  @moduledoc false
  alias Spire.{Effect, Power, Quantity, Relic, Target}

  def definition do
    owner = Target.relative(:self)

    body = Effect.draw(owner, Quantity.resource(owner, :exhaust_count))
    activation = Relic.active(body, max_per_combat: 1)
    Relic.new("BGDead Branch", Power.new("BGDead Branch", [], active: activation))
  end
end
