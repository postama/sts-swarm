defmodule Spire.Content.BoardGame.Cards.Vigilance do
  @moduledoc "Solo Vigilance and upgrade (teammate Block selection unported); printed-card verification pending."
  alias Spire.{Card, Effect, Program, Quantity, StanceChange, Target}
  def base, do: definition("BGVigilance", 2, upgrade: upgraded())
  def upgraded, do: definition("BGVigilance+", 3, [])
  def definitions, do: [base(), upgraded()]

  defp definition(key, block, options) do
    own = Target.relative(:self)

    body =
      Program.sequence([
        Effect.gain_card_block(own, Quantity.literal(:block, block)),
        StanceChange.new(own, :calm)
      ])

    Card.new(
      key,
      Quantity.literal(:energy, 2),
      :skill,
      body,
      options ++ [rarity: :basic, character: :watcher]
    )
  end
end
