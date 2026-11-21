defmodule Spire.Content.BoardGame.Cards.RiddleWithHoles do
  @moduledoc "Riddle with Holes and upgrade; printed-card verification pending."
  alias Spire.{Card, Quantity, Shivs, Target}
  def base, do: definition("BGRiddleWithHoles", 4, upgrade: upgraded())
  def upgraded, do: definition("BGRiddleWithHoles+", 5, [])
  def definitions, do: [base(), upgraded()]

  defp definition(key, tokens, options) do
    Card.new(
      key,
      Quantity.literal(:energy, 2),
      :skill,
      Shivs.gain(Target.relative(:self), Quantity.literal(:count, tokens)),
      options ++ [rarity: :uncommon, character: :silent]
    )
  end
end
