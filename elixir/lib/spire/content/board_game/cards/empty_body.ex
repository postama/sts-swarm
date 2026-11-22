defmodule Spire.Content.BoardGame.Cards.EmptyBody do
  @moduledoc "Empty Body and upgrade; printed-card verification pending."
  alias Spire.{Card, Effect, Program, Quantity, StanceChange, Target}
  def base, do: definition("BGEmptyBody", 2, upgrade: upgraded())
  def upgraded, do: definition("BGEmptyBody+", 3, [])
  def definitions, do: [base(), upgraded()]

  defp definition(key, block, options) do
    own = Target.relative(:self)

    Card.new(
      key,
      Quantity.literal(:energy, 1),
      :skill,
      Program.sequence([
        Effect.gain_card_block(own, Quantity.literal(:block, block)),
        StanceChange.new(own, :neutral)
      ]),
      options ++ [rarity: :common, character: :watcher]
    )
  end
end
