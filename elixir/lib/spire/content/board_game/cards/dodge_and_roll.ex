defmodule Spire.Content.BoardGame.Cards.DodgeAndRoll do
  @moduledoc "DodgeAndRoll and upgrade; Python/imported text reference, fresh printed check pending."
  alias Spire.{Card, Program, Quantity, Target, Effect}
  def base, do: definition("BGDodgeAndRoll", 2, upgrade: upgraded())
  def upgraded, do: definition("BGDodgeAndRoll+", 3, [])
  def definitions, do: [base(), upgraded()]

  defp definition(key, amount, options) do
    own = Target.relative(:self)

    Card.new(
      key,
      Quantity.literal(:energy, 1),
      :skill,
      Program.repeat(
        Quantity.literal(:count, amount),
        Effect.gain_card_block(own, Quantity.literal(:block, 1))
      ),
      options ++ [rarity: :common, character: :silent]
    )
  end
end
