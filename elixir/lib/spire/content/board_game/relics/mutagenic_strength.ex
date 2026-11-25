defmodule Spire.Content.BoardGame.Relics.MutagenicStrength do
  @moduledoc false
  alias Spire.{Power, Program, Quantity, Relic, Target, Trigger}

  def definition do
    owner = Target.relative(:self)
    body = Program.temporary_strength(owner, Quantity.literal(:strength, 1))
    trigger = Trigger.new(:combat_start, body, actor: owner)
    Relic.new("BGMutagenicStrength", Power.new("BGMutagenicStrength", [trigger]))
  end
end
