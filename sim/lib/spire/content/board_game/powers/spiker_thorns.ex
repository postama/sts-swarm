defmodule Spire.Content.BoardGame.Powers.SpikerThorns do
  @moduledoc "Retaliates once when the owner is targeted by an Attack."
  alias Spire.{AttackRetaliation, Power, Quantity}

  def definition do
    damage = Quantity.as(:damage, Quantity.power(:stacks))
    Power.new("BGSpiker", [], max_stacks: 5, attack_retaliation: AttackRetaliation.new(damage))
  end
end
