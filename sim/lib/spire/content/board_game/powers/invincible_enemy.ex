defmodule Spire.Content.BoardGame.Powers.InvincibleEnemy do
  @moduledoc "The Heart cannot receive Weak or fall below a party-size HP floor."
  alias Spire.{Power, Quantity}

  def definition(floor \\ 50) when floor in [50, 60] do
    hp = Quantity.multiply(Quantity.literal(:hp, floor), Quantity.shared(:player_count))
    Power.new("BGInvinciblePower", [], max_stacks: 1, hp_floor: hp, blocked_gains: [:weak])
  end
end
