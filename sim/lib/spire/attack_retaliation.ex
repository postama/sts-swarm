defmodule Spire.AttackRetaliation do
  @moduledoc "A once-per-target retaliation at the end of an Attack in an ongoing combat."
  alias Spire.Quantity

  @enforce_keys [:damage]
  defstruct [:damage]

  def new(%Quantity{unit: :damage} = damage), do: %__MODULE__{damage: damage}

  def mechanics(rule),
    do: %{
      damage: Quantity.mechanics(rule.damage),
      timing: :attack_played,
      scope: :targeted_once,
      requires_ongoing_combat: true
    }
end
