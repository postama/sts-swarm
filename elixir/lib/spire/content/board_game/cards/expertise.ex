defmodule Spire.Content.BoardGame.Cards.Expertise do
  @moduledoc """
  Expertise and upgrade; pinned BGGreen/BGExpertise.java at
  6001b5c26cca103085d9cf36eb44b5f405c52cb9 and Python cards/expertise.py.
  Printed checks and delegated Java action inspection remain pending.
  """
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
