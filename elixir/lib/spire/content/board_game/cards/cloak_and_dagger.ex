defmodule Spire.Content.BoardGame.Cards.CloakAndDagger do
  @moduledoc "Cloak and Dagger and upgrade; printed-card verification pending."
  alias Spire.{Card, Effect, Program, Quantity, Shivs, Target}
  def base, do: definition("BGCloakAndDagger", 1, upgrade: upgraded())
  def upgraded, do: definition("BGCloakAndDagger+", 2, [])
  def definitions, do: [base(), upgraded()]

  defp definition(key, tokens, options) do
    own = Target.relative(:self)

    Card.new(
      key,
      Quantity.literal(:energy, 1),
      :skill,
      Program.sequence([
        Shivs.gain(own, Quantity.literal(:count, tokens)),
        Effect.gain_card_block(own, Quantity.literal(:block, 1))
      ]),
      options ++ [rarity: :common, character: :silent]
    )
  end
end
