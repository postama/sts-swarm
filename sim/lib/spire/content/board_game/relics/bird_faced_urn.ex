defmodule Spire.Content.BoardGame.Relics.BirdFacedUrn do
  @moduledoc false
  alias Spire.{Effect, Power, Quantity, Relic, Target, Trigger}

  def definition do
    owner = Target.relative(:self)
    body = Effect.gain_block(owner, Quantity.literal(:block, 1))
    trigger = Trigger.new(:power_played, body, actor: owner)
    Relic.new("BGBird Faced Urn", Power.new("BGBird Faced Urn", [trigger]))
  end
end
