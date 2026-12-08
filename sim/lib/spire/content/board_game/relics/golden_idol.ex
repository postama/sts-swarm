defmodule Spire.Content.BoardGame.Relics.GoldenIdol do
  @moduledoc false
  alias Spire.{Effect, Power, Quantity, Relic, Target, Trigger}

  def definition do
    owner = Target.relative(:self)
    gold = Effect.gain_gold(owner, Quantity.literal(:gold, 1))
    trigger = Trigger.new(:combat_end, gold, actor: owner)
    Relic.new("BGGolden Idol", Power.new("BGGolden Idol", [trigger]))
  end
end
