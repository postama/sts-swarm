defmodule Spire.Content.BoardGame.Cards.Dash do
  @moduledoc "Dash and upgrade; printed-card verification pending."
  alias Spire.{Card, Effect, Program, Quantity, Target}
  def base, do: definition("BGDash", 2, upgrade: upgraded())
  def upgraded, do: definition("BGDash+", 3, [])
  def definitions, do: [base(), upgraded()]

  defp definition(key, amount, options) do
    own = Target.relative(:self)

    Card.new(
      key,
      Quantity.literal(:energy, 2),
      :attack,
      Program.sequence([
        Program.hits(own, [Target.relative(:target)], [Quantity.literal(:damage, amount)]),
        Effect.gain_card_block(own, Quantity.literal(:block, amount))
      ]),
      options ++ [target: :enemy, rarity: :uncommon, character: :silent]
    )
  end
end
