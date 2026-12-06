defmodule Spire.Content.BoardGame.Powers.ChampAnger do
  @moduledoc "The first defeat heals 40/45 HP per player and immediately selects the first Fury action."
  alias Spire.{EnemyRecovery, Power, Quantity}

  def definition(heal \\ 40, fury_index \\ 3) do
    amount = Quantity.multiply(Quantity.literal(:hp, heal), Quantity.shared(:player_count))
    recovery = EnemyRecovery.new(amount, next_index: fury_index)
    Power.new("BGChampPhase2WarningPower", [], max_stacks: 1, enemy_recovery: recovery)
  end
end
