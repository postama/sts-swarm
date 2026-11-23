defmodule Spire.Content.BoardGame.Cards.GhostlyArmor do
  @moduledoc "GhostlyArmor and upgrade; Python/imported text reference, fresh printed check pending."
  alias Spire.{Card, Effect, Quantity, Target}
  def base, do: definition("BGGhostly Armor", 2, upgrade: upgraded())
  def upgraded, do: definition("BGGhostly Armor+", 3, [])
  def definitions, do: [base(), upgraded()]

  defp definition(key, amount, options) do
    Card.new(
      key,
      Quantity.literal(:energy, 1),
      :skill,
      Effect.gain_card_block(Target.relative(:self), Quantity.literal(:block, amount)),
      options ++ [ethereal: true, rarity: :uncommon, character: :ironclad]
    )
  end
end
