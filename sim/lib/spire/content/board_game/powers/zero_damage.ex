defmodule Spire.Content.BoardGame.Powers.ZeroDamage do
  @moduledoc "Damage dealt by the affected player is zero through the end of the turn."
  alias Spire.{Power, Quantity}

  def definition do
    Power.new("BoardGame:BGZeroDamagePower", [],
      max_stacks: 1,
      duration: :end_turn,
      outgoing_damage_cap: Quantity.literal(:damage, 0)
    )
  end
end
