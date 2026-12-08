defmodule Spire.Content.BoardGame.Potions.SwiftPotion do
  @moduledoc false
  alias Spire.{Effect, Potion, Quantity, Target}

  def definition do
    Potion.new("BGSwift Potion",
      body: Effect.draw(Target.relative(:self), Quantity.literal(:count, 3))
    )
  end
end
