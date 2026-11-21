defmodule Spire.Content.BoardGame.Cards.EmptyMind do
  @moduledoc "Empty Mind and upgrade; printed-card verification pending."
  alias Spire.{Card, Effect, Program, Quantity, StanceChange, Target}
  def base, do: definition("BGEmptyMind", 2, upgrade: upgraded())
  def upgraded, do: definition("BGEmptyMind+", 3, [])
  def definitions, do: [base(), upgraded()]

  defp definition(key, draw, options) do
    own = Target.relative(:self)

    Card.new(
      key,
      Quantity.literal(:energy, 1),
      :skill,
      Program.sequence([
        Effect.draw(own, Quantity.literal(:count, draw)),
        StanceChange.new(own, :neutral)
      ]),
      options ++ [rarity: :uncommon, character: :watcher]
    )
  end
end
