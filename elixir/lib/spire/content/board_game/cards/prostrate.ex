defmodule Spire.Content.BoardGame.Cards.Prostrate do
  @moduledoc "Prostrate and upgrade; Python/imported text reference, printed checks and surplus provenance pending."
  alias Spire.{Card, Quantity, Target, Effect, Program, Miracles}
  def base, do: definition("BGProstrate", 1, upgrade: upgraded())
  def upgraded, do: definition("BGProstrate+", 2, [])
  def definitions, do: [base(), upgraded()]

  defp definition(key, amount, options) do
    own = Target.relative(:self)

    Card.new(
      key,
      Quantity.literal(:energy, 1),
      :skill,
      Program.sequence([
        Effect.gain_card_block(own, Quantity.literal(:block, amount)),
        Miracles.card_gain(own, Quantity.literal(:count, 1))
      ]),
      options ++ [rarity: :uncommon, character: :watcher]
    )
  end
end
