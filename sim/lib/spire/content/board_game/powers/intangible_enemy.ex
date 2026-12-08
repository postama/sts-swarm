defmodule Spire.Content.BoardGame.Powers.IntangibleEnemy do
  @moduledoc "The owner cannot lose HP while the indicated enemy action is active."
  alias Spire.{Power, Quantity, Target}

  def definition do
    Power.new("BGIntangibleEnemy", [],
      max_stacks: 1,
      duration: :enemy_action,
      hp_floor: Quantity.resource(Target.relative(:self), :max_hp)
    )
  end
end
