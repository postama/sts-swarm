defmodule Spire.Content.BoardGame.Cards.BladeDance do
  @moduledoc "Blade Dance and upgrade; printed-card verification pending."
  alias Spire.{Card, Quantity, Shivs, Target}
  def base, do: definition("BGBladeDance", 2, upgrade: upgraded())
  def upgraded, do: definition("BGBladeDance+", 3, [])
  def definitions, do: [base(), upgraded()]

  defp definition(key, tokens, options) do
    Card.new(
      key,
      Quantity.literal(:energy, 1),
      :skill,
      Shivs.gain(Target.relative(:self), Quantity.literal(:count, tokens)),
      options ++ [rarity: :common, character: :silent]
    )
  end
end
