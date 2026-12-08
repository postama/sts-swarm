defmodule Spire.Content.BoardGame.Potions.SneckoOil do
  @moduledoc false
  alias Spire.{CardSupply, Effect, Potion, Program, Quantity, Target}
  alias Spire.Content.BoardGame.Cards.Dazed

  def definition do
    self = Target.relative(:self)

    effects =
      Program.sequence([
        Effect.draw(self, Quantity.literal(:count, 5)),
        CardSupply.new(self, Dazed.base(), Quantity.literal(:count, 2), :draw_top)
      ])

    Potion.new("BGSneckoOil", body: effects)
  end
end
