defmodule Spire.Content.BoardGame.Cards.Rupture do
  @moduledoc """
  Rupture and upgrade; Python cards/rupture.py and imported BGRupture localization.
  Repository records printed Strength-before-HP order; pinned Java reverses it.
  Reference commit 6001b5c26cca103085d9cf36eb44b5f405c52cb9. Independent printed inspection pending.
  """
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
