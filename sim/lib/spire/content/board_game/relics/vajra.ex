defmodule Spire.Content.BoardGame.Relics.Vajra do
  @moduledoc false
  alias Spire.{Power, Program, Quantity, Relic, Target}

  def definition do
    owner = Target.relative(:self)
    body = Program.temporary_strength(owner, Quantity.literal(:strength, 1))
    trigger = Relic.die_trigger(owner, [2], body)
    Relic.new("BGVajra", Power.new("BGVajra", [trigger]))
  end
end
