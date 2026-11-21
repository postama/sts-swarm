defmodule Spire.Content.BoardGame.Cards.MasterOfStrategy do
  @moduledoc "Master of Strategy and upgrade; printed-card verification pending."
  alias Spire.{Card, Effect, Quantity, Target}
  def base, do: definition("BGMaster of Strategy", 3, upgrade: upgraded())
  def upgraded, do: definition("BGMaster of Strategy+", 4, [])
  def definitions, do: [base(), upgraded()]

  defp definition(key, count, options),
    do:
      Card.new(
        key,
        Quantity.literal(:energy, 0),
        :skill,
        Effect.draw(Target.relative(:self), Quantity.literal(:count, count)),
        options ++ [destination: :exhaust, rarity: :rare]
      )
end
