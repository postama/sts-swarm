defmodule Spire.Content.BoardGame.Cards.Skewer do
  @moduledoc "Skewer and upgrade; printed-card verification pending."
  alias Spire.{Card, CardCost, Program, Quantity, Target}
  def base, do: definition("BGSkewer", 1, 1, upgrade: upgraded())
  def upgraded, do: definition("BGSkewer+", 2, 0, [])
  def definitions, do: [base(), upgraded()]

  defp definition(key, damage, bonus, options) do
    hits =
      Quantity.add(
        Quantity.as(:count, Quantity.played_card(:x_energy)),
        Quantity.literal(:count, bonus)
      )

    Card.new(
      key,
      CardCost.x(),
      :attack,
      Program.hits(
        Target.relative(:self),
        [Target.relative(:target)],
        [Quantity.literal(:damage, damage)],
        hits
      ),
      options ++ [target: :enemy, rarity: :uncommon, character: :silent]
    )
  end
end
