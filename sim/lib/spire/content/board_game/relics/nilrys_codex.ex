defmodule Spire.Content.BoardGame.Relics.NilrysCodex do
  @moduledoc false
  alias Spire.{DieAbilityCopy, Effect, Quantity, Power, Relic, Target}

  def definition do
    owner = Target.relative(:self)
    draw = Effect.draw(owner, Quantity.literal(:count, 1))
    copy = DieAbilityCopy.new(owner, [2], draw)
    triggers = [Relic.die_trigger(owner, [2], draw), Relic.die_trigger(owner, [4], copy)]
    Relic.new("BGNilry's Codex", Power.new("BGNilry's Codex", triggers))
  end
end
