defmodule Spire.Content.BoardGame.Cards.Flechettes do
  @moduledoc "Flechettes and upgrade; printed-card verification pending."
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
