defmodule Spire.Content.BoardGame.Powers.Haste do
  @moduledoc "The first defeat heals Time Eater, removes debuffs, and gives Strength."
  alias Spire.{EnemyRecovery, Power, Quantity}

  def definition(per_player \\ 30) when per_player in [30, 32] do
    amount = Quantity.multiply(Quantity.literal(:hp, per_player), Quantity.shared(:player_count))

    recovery =
      EnemyRecovery.new(amount,
        clear: [:vulnerable, :weak],
        strength: Quantity.literal(:strength, 1)
      )

    Power.new("BGTimeEaterPhase2WarningPower", [], max_stacks: 1, enemy_recovery: recovery)
  end
end
