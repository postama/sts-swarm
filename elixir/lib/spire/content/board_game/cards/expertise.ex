defmodule Spire.Content.BoardGame.Cards.Expertise do
  @moduledoc "Expertise and upgrade; printed-card verification pending."
  alias Spire.{Card, Effect, Quantity, Target}
  def base, do: definition("BGExpertise", 6, upgrade: upgraded())
  def upgraded, do: definition("BGExpertise+", 7, [])
  def definitions, do: [base(), upgraded()]

  defp definition(key, target, options) do
    own = Target.relative(:self)

    deficit =
      Quantity.subtract(Quantity.literal(:count, target), Quantity.resource(own, :hand_count))

    Card.new(
      key,
      Quantity.literal(:energy, 1),
      :skill,
      Effect.draw(own, deficit),
      options ++ [rarity: :uncommon, character: :silent]
    )
  end
end
