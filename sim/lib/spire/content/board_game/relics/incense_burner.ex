defmodule Spire.Content.BoardGame.Relics.IncenseBurner do
  @moduledoc false
  alias Spire.{Power, PowerChange, Quantity, Relic, Target}
  alias Spire.Content.BoardGame.Powers.InvinciblePlayer

  def definition do
    owner = Target.relative(:self)

    protection =
      PowerChange.new(
        :apply_power,
        owner,
        InvinciblePlayer.definition(),
        Quantity.literal(:count, 1)
      )

    triggers = [Relic.die_trigger(owner, [6], protection)]
    Relic.new("BGIncense Burner", Power.new("BGIncense Burner", triggers))
  end
end
