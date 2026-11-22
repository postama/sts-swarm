defmodule Spire.Miracles do
  @moduledoc "Miracle token gains composed from typed resources and explicit overflow policy."
  alias Spire.{Condition, Effect, Program, Quantity}

  def rules do
    %{
      capacity: Quantity.mechanics(Quantity.literal(:count, 5)),
      use: %{
        tokens_spent: Quantity.mechanics(Quantity.literal(:count, 1)),
        energy_gained: Quantity.mechanics(Quantity.literal(:energy, 1))
      },
      ordinary_energy_cap: Quantity.mechanics(Quantity.literal(:energy, 6)),
      direct_card_payment: :energy_first_then_miracles,
      token_lifetime: :combat
    }
  end

  @doc "Card-source gain: Python converts manual-play surplus to Energy, but not free autoplay surplus."
  def card_gain(owner, count) do
    total = Quantity.add(Quantity.resource(owner, :miracles), count)

    with_conversion =
      Program.snapshot(
        total,
        Program.sequence([
          Effect.gain_miracles(owner, count),
          Effect.gain_energy(
            owner,
            Quantity.as(
              :energy,
              Quantity.subtract(Quantity.saved(:count), Quantity.literal(:count, 5))
            )
          )
        ])
      )

    Program.conditional(
      Condition.compare(:eq, Quantity.played_card(:manual_play), Quantity.literal(:count, 1)),
      with_conversion,
      Effect.gain_miracles(owner, count)
    )
  end
end
