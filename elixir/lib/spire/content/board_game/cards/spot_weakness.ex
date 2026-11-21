defmodule Spire.Content.BoardGame.Cards.SpotWeakness do
  @moduledoc "Solo Spot Weakness and upgrade (teammate selection unported); printed-card verification pending."
  alias Spire.{Card, Condition, Effect, Program, Quantity, Target}
  def base, do: definition("BGSpot Weakness", 3, upgrade: upgraded())
  def upgraded, do: definition("BGSpot Weakness+", 4, [])
  def definitions, do: [base(), upgraded()]

  defp definition(key, maximum, options) do
    condition =
      Condition.all([
        Condition.die_rolled(),
        Condition.compare(:lte, Quantity.shared(:die_face), Quantity.literal(:die_face, maximum))
      ])

    body =
      Program.conditional(
        condition,
        Effect.gain_strength(Target.relative(:self), Quantity.literal(:strength, 1))
      )

    Card.new(
      key,
      Quantity.literal(:energy, 1),
      :skill,
      body,
      options ++ [rarity: :uncommon, character: :ironclad]
    )
  end
end
