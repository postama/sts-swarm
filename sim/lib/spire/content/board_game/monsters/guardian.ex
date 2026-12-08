defmodule Spire.Content.BoardGame.Monsters.Guardian do
  @moduledoc false
  alias Spire.{
    Condition,
    Effect,
    EnemyDefinition,
    EnemyPattern,
    PowerChange,
    Program,
    Quantity,
    Target
  }

  alias Spire.Content.BoardGame.Powers.{ModeShift, SharpHide}
  import Spire.Content.BoardGame.Monsters.Actions

  def definitions do
    for {suffix, block, bash, roll} <- [{"", 5, 6, 2}, {"_a10", 6, 7, 3}] do
      guard = Quantity.multiply(Quantity.literal(:block, block), Quantity.shared(:player_count))
      blocked = ModeShift.blocked?()

      script = [
        move([hit([2], :party), Effect.gain_block(Target.relative(:self), guard)], next_index: 1),
        move([Program.conditional(blocked, hit([bash], :party))],
          intent: [power(:apply_power, ModeShift.definition())],
          branches: [{Condition.negate(blocked), 2}],
          next_index: 0
        ),
        move([hit([roll], :party)],
          intent: [power(:apply_power, SharpHide.definition())],
          next_index: 3
        ),
        move([hit([4], :party), strength(1), power(:remove_power, SharpHide.definition())],
          next_index: 0
        )
      ]

      EnemyDefinition.new("BGTheGuardian" <> suffix, 40, EnemyPattern.new(script: script))
    end
  end

  defp power(operation, definition),
    do:
      PowerChange.new(operation, Target.relative(:self), definition, Quantity.literal(:count, 1))
end
