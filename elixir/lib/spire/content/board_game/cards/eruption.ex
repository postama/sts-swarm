defmodule Spire.Content.BoardGame.Cards.Eruption do
  @moduledoc "Eruption and upgrade; printed-card verification pending."
  alias Spire.{Card, Program, Quantity, StanceChange, Target}
  def base, do: definition("BGEruption", 2, upgrade: upgraded())
  def upgraded, do: definition("BGEruption+", 1, [])
  def definitions, do: [base(), upgraded()]

  defp definition(key, cost, options) do
    own = Target.relative(:self)

    body =
      Program.sequence([
        Program.hits(own, [Target.relative(:target)], [Quantity.literal(:damage, 2)]),
        StanceChange.new(own, :wrath)
      ])

    Card.new(
      key,
      Quantity.literal(:energy, cost),
      :attack,
      body,
      options ++ [target: :enemy, rarity: :basic, character: :watcher]
    )
  end
end
