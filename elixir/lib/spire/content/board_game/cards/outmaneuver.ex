defmodule Spire.Content.BoardGame.Cards.Outmaneuver do
  @moduledoc """
  Outmaneuver and upgrade; pinned BGGreen/BGOutmaneuver.java at
  6001b5c26cca103085d9cf36eb44b5f405c52cb9 and Python cards/outmaneuver.py.
  Printed checks and copy/replay mechanics remain in the final audit.
  """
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
