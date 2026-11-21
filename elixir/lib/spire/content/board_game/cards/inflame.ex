defmodule Spire.Content.BoardGame.Cards.Inflame do
  @moduledoc "Inflame and upgrade; printed-card verification pending."
  alias Spire.{Card, Effect, Quantity, Target}
  def base, do: definition("BGInflame", 2, upgrade: upgraded())
  def upgraded, do: definition("BGInflame+", 1, [])
  def definitions, do: [base(), upgraded()]

  defp definition(key, cost, options),
    do:
      Card.new(
        key,
        Quantity.literal(:energy, cost),
        :power,
        Effect.gain_strength(Target.relative(:self), Quantity.literal(:strength, 1)),
        options ++ [rarity: :uncommon, character: :ironclad]
      )
end
