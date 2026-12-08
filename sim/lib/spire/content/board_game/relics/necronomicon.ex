defmodule Spire.Content.BoardGame.Relics.Necronomicon do
  @moduledoc false
  alias Spire.{Power, PowerChange, Quantity, Relic, Target}
  alias Spire.Content.BoardGame.Powers.DoubleAttack

  def definition do
    owner = Target.relative(:self)

    copies =
      PowerChange.new(:apply_power, owner, DoubleAttack.definition(), Quantity.literal(:count, 1))

    triggers = [Relic.die_trigger(owner, [1], copies)]
    Relic.new("BGNecronomicon", Power.new("BGNecronomicon", triggers))
  end
end
