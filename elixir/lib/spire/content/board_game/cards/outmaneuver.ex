defmodule Spire.Content.BoardGame.Cards.Outmaneuver do
  @moduledoc "Outmaneuver and upgrade; printed-card verification pending."
  alias Spire.{Card, Condition, Effect, Program, Quantity, Target}
  def base, do: definition("BGOutmaneuver", 2, upgrade: upgraded())
  def upgraded, do: definition("BGOutmaneuver+", 3, [])
  def definitions, do: [base(), upgraded()]

  defp definition(key, energy, options) do
    retained =
      Condition.compare(
        :gt,
        Quantity.played_card(:retained_last_turn),
        Quantity.literal(:count, 0)
      )

    Card.new(
      key,
      Quantity.literal(:energy, 0),
      :skill,
      Program.conditional(
        retained,
        Effect.gain_energy(Target.relative(:self), Quantity.literal(:energy, energy))
      ),
      options ++ [retain: true, rarity: :uncommon, character: :silent]
    )
  end
end
