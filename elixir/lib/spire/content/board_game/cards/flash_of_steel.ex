defmodule Spire.Content.BoardGame.Cards.FlashOfSteel do
  @moduledoc "Flash of Steel and upgrade; printed-card verification pending."
  alias Spire.{Card, Effect, Program, Quantity, Target}
  def base, do: definition("BGFlash of Steel", :exhaust, upgrade: upgraded())
  def upgraded, do: definition("BGFlash of Steel+", :discard, [])
  def definitions, do: [base(), upgraded()]

  defp definition(key, destination, options) do
    own = Target.relative(:self)

    Card.new(
      key,
      Quantity.literal(:energy, 0),
      :attack,
      Program.sequence([
        Program.hits(own, [Target.relative(:target)], [Quantity.literal(:damage, 1)]),
        Effect.draw(own, Quantity.literal(:count, 1))
      ]),
      options ++ [target: :enemy, destination: destination, rarity: :uncommon]
    )
  end
end
