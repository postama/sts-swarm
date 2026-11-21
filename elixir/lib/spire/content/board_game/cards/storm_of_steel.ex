defmodule Spire.Content.BoardGame.Cards.StormOfSteel do
  @moduledoc """
  Storm of Steel and upgrade; Python cards/storm_of_steel.py and pinned
  BGGreen/BGStormOfSteel.java plus actions/BGStormOfSteelAction.java at
  6001b5c26cca103085d9cf36eb44b5f405c52cb9. Printed checks remain pending.
  """
  alias Spire.{Card, CardMove, CardRef, ChooseCards, Quantity, Shivs, Target}
  def base, do: definition("BGStormOfSteel", 0, upgrade: upgraded())
  def upgraded, do: definition("BGStormOfSteel+", 1, [])
  def definitions, do: [base(), upgraded()]

  defp definition(key, bonus, options) do
    own = Target.relative(:self)

    Card.new(
      key,
      Quantity.literal(:energy, 1),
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
          Shivs.gain(
            own,
            Quantity.add(Quantity.selection_count(), Quantity.literal(:count, bonus))
          )
      ),
      options ++ [rarity: :rare, character: :silent]
    )
  end
end
