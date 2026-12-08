defmodule Spire.Content.BoardGame.Powers.ModeShift do
  @moduledoc "Preserves Block through the live mode decision, then clears it after that enemy action."
  alias Spire.{Condition, Effect, Power, Quantity, Target}

  def definition do
    owner = Target.relative(:self)
    clear = Effect.lose_block(owner, Quantity.resource(owner, :block))

    Power.new("BGMode Shift", [],
      max_stacks: 1,
      duration: :enemy_action,
      reset_retention: [:block],
      expiry: clear
    )
  end

  def blocked? do
    Condition.compare(
      :gt,
      Quantity.resource(Target.relative(:self), :block),
      Quantity.literal(:block, 0)
    )
  end
end
