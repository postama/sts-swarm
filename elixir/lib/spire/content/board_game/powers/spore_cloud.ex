defmodule Spire.Content.BoardGame.Powers.SporeCloud do
  @moduledoc "When this enemy dies during combat, apply Vulnerable to its row's player."
  alias Spire.{Condition, Effect, Power, Quantity, Target, Trigger}

  def definition do
    owner = Target.relative(:self)
    player = Target.relative(:row_player)
    amount = Quantity.multiply(Quantity.literal(:vulnerable, 1), Quantity.power(:stacks))

    continuing =
      Condition.compare(:gt, Quantity.shared(:living_enemy_count), Quantity.literal(:count, 0))

    Power.new("BGSpore Cloud", [
      Trigger.new(:actor_defeated, Effect.apply_vulnerable(player, amount),
        actor: owner,
        condition: continuing
      )
    ])
  end
end
