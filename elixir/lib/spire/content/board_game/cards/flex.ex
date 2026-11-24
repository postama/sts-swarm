defmodule Spire.Content.BoardGame.Cards.Flex do
  @moduledoc "Flex and upgrade; printed-card verification pending."
  alias Spire.{Card, Program, Quantity, Target}
  def base, do: definition("BGFlex", :exhaust, upgrade: upgraded())
  def upgraded, do: definition("BGFlex+", :discard, [])
  def definitions, do: [base(), upgraded()]

  defp definition(key, destination, options) do
    own = Target.relative(:self)
    body = Program.temporary_strength(own, Quantity.literal(:strength, 1))

    Card.new(
      key,
      Quantity.literal(:energy, 0),
      :skill,
      body,
      options ++ [destination: destination, rarity: :common, character: :ironclad]
    )
  end
end
