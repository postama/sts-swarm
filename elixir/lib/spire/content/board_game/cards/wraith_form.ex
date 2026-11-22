defmodule Spire.Content.BoardGame.Cards.WraithForm do
  @moduledoc "Wraith Form and upgrade; Python/imported rounds, fresh printed verification pending."
  alias Spire.{Card, CardMove, CardRef, PowerChange, Program, Quantity, Target, TimedPower}
  alias Spire.Content.BoardGame.Powers.{InvinciblePlayer, WraithForm}
  def base, do: definition("BGWraithForm", 2, upgrade: upgraded())
  def upgraded, do: definition("BGWraithForm+", 3, [])
  def definitions, do: [base(), upgraded()]

  defp definition(key, rounds, options) do
    own = Target.relative(:self)

    body =
      Program.sequence([
        PowerChange.new(
          :apply_power,
          own,
          InvinciblePlayer.definition(),
          Quantity.literal(:count, 1)
        ),
        TimedPower.new(
          own,
          WraithForm.definition(),
          Quantity.literal(:count, rounds),
          CardMove.new(own, CardRef.relative(:source), :powers, :exhaust, :expiry),
          :except_final
        )
      ])

    Card.new(
      key,
      Quantity.literal(:energy, 3),
      :power,
      body,
      options ++ [rarity: :rare, character: :silent]
    )
  end
end
