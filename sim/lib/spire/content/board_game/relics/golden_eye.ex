defmodule Spire.Content.BoardGame.Relics.GoldenEye do
  @moduledoc false
  alias Spire.{Power, Quantity, Relic, Scry, Target}

  def definition do
    owner = Target.relative(:self)

    body = Scry.new(owner, Quantity.literal(:count, 3))
    activation = Relic.active(body, max_per_combat: 1)
    Relic.new("BGGoldenEye", Power.new("BGGoldenEye", [], active: activation))
  end
end
