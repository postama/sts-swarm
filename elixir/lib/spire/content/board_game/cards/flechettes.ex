defmodule Spire.Content.BoardGame.Cards.Flechettes do
  @moduledoc """
  Flechettes and upgrade; Python cards/flechettes.py and pinned BGGreen/BGFlechettes.java
  plus actions/BGFlechetteAction.java at 6001b5c26cca103085d9cf36eb44b5f405c52cb9.
  Independent printed-card verification remains pending.
  """
  alias Spire.{Card, CardFilter, Program, Quantity, Target}
  def base, do: definition("BGFlechettes", 0, upgrade: upgraded())
  def upgraded, do: definition("BGFlechettes+", 1, [])
  def definitions, do: [base(), upgraded()]

  defp definition(key, extra, options) do
    own = Target.relative(:self)

    body =
      Program.snapshot_card_count(
        own,
        :hand,
        CardFilter.kind(:skill),
        Program.hits(
          own,
          [Target.relative(:target)],
          [Quantity.literal(:damage, 1)],
          Quantity.add(Quantity.saved(:count), Quantity.literal(:count, extra))
        )
      )

    Card.new(
      key,
      Quantity.literal(:energy, 1),
      :attack,
      body,
      options ++ [target: :enemy, rarity: :uncommon, character: :silent]
    )
  end
end
