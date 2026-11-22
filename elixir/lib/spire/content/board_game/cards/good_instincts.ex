defmodule Spire.Content.BoardGame.Cards.GoodInstincts do
  @moduledoc "GoodInstincts and upgrade; Python/imported text reference, fresh printed check pending."
  alias Spire.{Card, Effect, Quantity, Target}
  def base, do: definition("BGGood Instincts", 1, upgrade: upgraded())
  def upgraded, do: definition("BGGood Instincts+", 2, [])
  def definitions, do: [base(), upgraded()]

  defp definition(key, amount, options) do
    Card.new(
      key,
      Quantity.literal(:energy, 0),
      :skill,
      Effect.gain_card_block(Target.relative(:self), Quantity.literal(:block, amount)),
      options ++ [rarity: :uncommon]
    )
  end
end
