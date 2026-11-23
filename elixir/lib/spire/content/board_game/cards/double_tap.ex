defmodule Spire.Content.BoardGame.Cards.DoubleTap do
  @moduledoc "Double Tap and upgrade; Python costs and imported next-Attack text, fresh printed values pending."
  alias Spire.{Card, PowerChange, Quantity, Target}
  alias Spire.Content.BoardGame.Powers.DoubleAttack
  def base, do: definition("BGDouble Tap", 1, upgrade: upgraded())
  def upgraded, do: definition("BGDouble Tap+", 0, [])
  def definitions, do: [base(), upgraded()]

  defp definition(key, cost, options) do
    body =
      PowerChange.new(
        :apply_power,
        Target.relative(:self),
        DoubleAttack.definition(),
        Quantity.literal(:count, 1)
      )

    Card.new(
      key,
      Quantity.literal(:energy, cost),
      :skill,
      body,
      options ++ [character: :ironclad, rarity: :rare, replayable: false]
    )
  end
end
