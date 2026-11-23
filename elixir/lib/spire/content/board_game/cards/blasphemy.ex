defmodule Spire.Content.BoardGame.Cards.Blasphemy do
  @moduledoc "Blasphemy; imported triple-grant then draw-pile Exhaust, Python costs/Retain; fresh printed values pending."
  alias Spire.{Card, PowerChange, Program, Quantity, Target}
  alias Spire.Content.BoardGame.Powers.TripleAttack
  def base, do: definition("BGBlasphemy", false, upgrade: upgraded())
  def upgraded, do: definition("BGBlasphemy+", true, [])
  def definitions, do: [base(), upgraded()]

  defp definition(key, retain, options) do
    own = Target.relative(:self)

    body =
      Program.sequence([
        PowerChange.new(
          :apply_power,
          own,
          TripleAttack.definition(),
          Quantity.literal(:count, 1)
        ),
        Program.transfer_all(own, :draw, :exhaust)
      ])

    Card.new(
      key,
      Quantity.literal(:energy, 2),
      :skill,
      body,
      options ++ [character: :watcher, rarity: :rare, destination: :exhaust, retain: retain]
    )
  end
end
