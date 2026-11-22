defmodule Spire.Content.BoardGame.Cards.Halt do
  @moduledoc "Halt and upgrade; printed-card verification pending."
  alias Spire.{Card, Condition, Effect, Program, Quantity, Target}
  def base, do: definition("BGHalt", 1, upgrade: upgraded())
  def upgraded, do: definition("BGHalt+", 2, [])
  def definitions, do: [base(), upgraded()]

  defp definition(key, bonus, options) do
    own = Target.relative(:self)

    Card.new(
      key,
      Quantity.literal(:energy, 0),
      :skill,
      Program.sequence([
        Effect.gain_card_block(own, Quantity.literal(:block, 1)),
        Program.conditional(
          Condition.stance_is(own, :wrath),
          Effect.gain_card_block(own, Quantity.literal(:block, bonus))
        )
      ]),
      options ++ [rarity: :common, character: :watcher]
    )
  end
end
