defmodule Spire.Content.BoardGame.Potions.GhostInAJar do
  @moduledoc false
  alias Spire.{Potion, PowerChange, Quantity, Target}
  alias Spire.Content.BoardGame.Powers.InvinciblePlayer

  def definition do
    guard =
      PowerChange.new(
        :apply_power,
        Target.relative(:self),
        InvinciblePlayer.definition(),
        Quantity.literal(:count, 1)
      )

    Potion.new("BGGhostInAJar", body: guard)
  end
end
