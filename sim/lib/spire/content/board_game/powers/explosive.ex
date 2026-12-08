defmodule Spire.Content.BoardGame.Powers.Explosive do
  @moduledoc "The exploding enemy is defeated when its action countdown reaches zero."
  alias Spire.{Effect, Power, Quantity, Target}

  def definition do
    owner = Target.relative(:self)
    defeat = Effect.defeat_if_hp_at_most(owner, Quantity.resource(owner, :max_hp))
    Power.new("Explosive", [], max_stacks: 3, duration: :enemy_action, expiry: defeat)
  end
end
