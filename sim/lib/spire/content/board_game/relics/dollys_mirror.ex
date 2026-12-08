defmodule Spire.Content.BoardGame.Relics.DollysMirror do
  @moduledoc false
  alias Spire.{DieAbilityCopy, Program, Power, Relic, Target}

  def definition do
    owner = Target.relative(:self)
    copy = DieAbilityCopy.new(owner, Enum.to_list(1..6), Program.sequence([]))
    triggers = [Relic.die_trigger(owner, [1], copy)]
    Relic.new("BGDollysMirror", Power.new("BGDollysMirror", triggers))
  end
end
