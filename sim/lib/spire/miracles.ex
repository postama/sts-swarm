defmodule Spire.Miracles do
  @moduledoc "Shared rules for Miracle tokens."
  alias Spire.{Effect, Quantity}

  def rules do
    %{
      capacity: Quantity.mechanics(Quantity.literal(:count, Spire.Actor.miracle_cap())),
      use: %{
        tokens_spent: Quantity.mechanics(Quantity.literal(:count, 1)),
        energy_gained: Quantity.mechanics(Quantity.literal(:energy, 1))
      },
      ordinary_energy_cap:
        Quantity.mechanics(Quantity.literal(:energy, Spire.Actor.energy_cap())),
      direct_card_payment: :energy_first_then_miracles,
      token_lifetime: :combat
    }
  end

  def card_gain(owner, count), do: Effect.gain_miracles(owner, count)
end
