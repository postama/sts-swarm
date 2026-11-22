defmodule Spire.Content.BoardGame.Cards.StormOfSteel do
  @moduledoc "Storm of Steel and upgrade; printed-card verification pending."
  alias Spire.{Card, CardFilter, CardMove, CardRef, ChooseCards, Quantity, Shivs, Target}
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
        Quantity.card_count(own, :hand, CardFilter.all([])),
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
