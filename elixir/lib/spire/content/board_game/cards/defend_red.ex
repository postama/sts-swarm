defmodule Spire.Content.BoardGame.Cards.DefendRed do
  @moduledoc "Ironclad Defend and upgrade; Python/imported text reference, fresh printed check pending."
  alias Spire.{Card, Effect, Quantity, Target}
  def base, do: definition("BGDefend_R", 1, upgrade: upgraded())
  def upgraded, do: definition("BGDefend_R+", 2, [])
  def definitions, do: [base(), upgraded()]

  defp definition(key, amount, options) do
    Card.new(
      key,
      Quantity.literal(:energy, 1),
      :skill,
      Effect.gain_card_block(Target.relative(:self), Quantity.literal(:block, amount)),
      options ++ [tags: [:starter_defend], rarity: :basic, character: :ironclad]
    )
  end
end
