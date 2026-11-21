defmodule Spire.Content.BoardGame.Cards.Rupture do
  @moduledoc "Rupture and upgrade; printed-card verification pending."
  alias Spire.{Card, Effect, Program, Quantity, Target}
  def base, do: definition("BGRupture", 1, upgrade: upgraded())
  def upgraded, do: definition("BGRupture+", 0, [])
  def definitions, do: [base(), upgraded()]

  defp definition(key, cost, options) do
    own = Target.relative(:self)

    Card.new(
      key,
      Quantity.literal(:energy, cost),
      :skill,
      Program.sequence([
        Effect.gain_strength(own, Quantity.literal(:strength, 1)),
        Effect.lose_hp(own, Quantity.literal(:hp, 1))
      ]),
      options ++ [rarity: :uncommon, character: :ironclad]
    )
  end
end
