defmodule Spire.Content.BoardGame.Cards.Protect do
  @moduledoc "Protect and upgrade; Python/imported text reference, fresh printed check pending."
  alias Spire.{Card, Effect, Quantity, Target}
  def base, do: definition("BGProtect", 3, upgrade: upgraded())
  def upgraded, do: definition("BGProtect+", 4, [])
  def definitions, do: [base(), upgraded()]

  defp definition(key, amount, options) do
    Card.new(
      key,
      Quantity.literal(:energy, 2),
      :skill,
      Effect.gain_card_block(Target.relative(:self), Quantity.literal(:block, amount)),
      options ++ [retain: true, rarity: :common, character: :watcher]
    )
  end
end
