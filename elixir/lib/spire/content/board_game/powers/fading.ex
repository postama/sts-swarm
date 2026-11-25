defmodule Spire.Content.BoardGame.Powers.Fading do
  @moduledoc "The Transient is defeated after its fourth completed action."
  alias Spire.{Effect, Power, Quantity, Target}

  def definition do
    owner = Target.relative(:self)
    defeat = Effect.defeat_if_hp_at_most(owner, Quantity.resource(owner, :max_hp))
    Power.new("Fading", [], max_stacks: 4, duration: :enemy_action, expiry: defeat)
  end
end
