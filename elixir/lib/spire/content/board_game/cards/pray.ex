defmodule Spire.Content.BoardGame.Cards.Pray do
  @moduledoc "Pray and upgrade; Python/imported text reference, printed checks and surplus provenance pending."
  alias Spire.{Card, Quantity, Target, Effect, Program, Miracles, DrawControl}
  def base, do: definition("BGPray", 1, upgrade: upgraded())
  def upgraded, do: definition("BGPray+", 2, [])
  def definitions, do: [base(), upgraded()]

  defp definition(key, amount, options) do
    own = Target.relative(:self)

    Card.new(
      key,
      Quantity.literal(:energy, 1),
      :skill,
      Program.sequence([
        Miracles.card_gain(own, Quantity.literal(:count, amount)),
        Effect.draw(own, Quantity.literal(:count, 2)),
        DrawControl.new(own, true)
      ]),
      options ++ [rarity: :uncommon, character: :watcher]
    )
  end
end
