defmodule Spire.Content.BoardGame.Potions.AncientPotion do
  @moduledoc false
  alias Spire.{Effect, Potion, Program, Quantity, Target}

  def definition do
    self = Target.relative(:self)

    Potion.new("BGAncientPotion",
      body:
        Program.sequence([
          Effect.remove_weak(self, Quantity.resource(self, :weak)),
          Effect.remove_vulnerable(self, Quantity.resource(self, :vulnerable))
        ])
    )
  end
end
