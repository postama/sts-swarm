defmodule Spire.Content.BoardGame.Relics.LoadedDie do
  @moduledoc false
  alias Spire.{DieAbilityCopy, Effect, Quantity, Power, Relic, Target}

  def definition do
    owner = Target.relative(:self)
    block = Effect.gain_block(owner, Quantity.literal(:block, 1))
    copy = DieAbilityCopy.new(owner, Enum.to_list(1..6), block)
    triggers = [Relic.die_trigger(owner, [4, 5], block), Relic.die_trigger(owner, [6], copy)]
    Relic.new("BoardGame:BGTheDieRelic", Power.new("BoardGame:BGTheDieRelic", triggers))
  end
end
