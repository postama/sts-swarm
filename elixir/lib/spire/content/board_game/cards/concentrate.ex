defmodule Spire.Content.BoardGame.Cards.Concentrate do
  @moduledoc """
  Concentrate and upgrade; pinned BGGreen/BGConcentrate.java and actions/BGConcentrateAction.java
  at 6001b5c26cca103085d9cf36eb44b5f405c52cb9 and Python cards/concentrate.py.
  Independent printed checks remain pending.
  """
  alias Spire.{Card, CardMove, CardRef, ChooseCards, Effect, Quantity, Target}
  def base, do: definition("BGConcentrate", 0, upgrade: upgraded())
  def upgraded, do: definition("BGConcentrate+", 1, [])
  def definitions, do: [base(), upgraded()]

  defp definition(key, bonus, options) do
    own = Target.relative(:self)

    Card.new(
      key,
      Quantity.literal(:energy, 0),
      :skill,
      ChooseCards.new(
        own,
        :hand,
        Quantity.literal(:count, 0),
        Quantity.literal(:count, 99),
        CardMove.new(own, CardRef.relative(:chosen), :hand, :discard, :manual_discard),
        timing: :simultaneous,
        order_by: :energy_desc,
        after_selection:
          Effect.gain_energy(
            own,
            Quantity.add(
              Quantity.as(:energy, Quantity.selection_count()),
              Quantity.literal(:energy, bonus)
            )
          )
      ),
      options ++ [destination: :exhaust, rarity: :uncommon, character: :silent]
    )
  end
end
