defmodule Spire.EncounterReward do
  @moduledoc "Rewards printed or recorded for an encounter, awaiting run-level claim decisions."
  alias Spire.Quantity

  @enforce_keys [:key]
  defstruct [:key, gold: 0, potion: false, relic: false, upgrade: false]

  def mechanics(%__MODULE__{} = reward) do
    %{
      gold: Quantity.mechanics(Quantity.literal(:gold, reward.gold)),
      potion: reward.potion,
      relic: reward.relic,
      upgrade: reward.upgrade
    }
  end
end
