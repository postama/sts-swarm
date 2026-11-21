defmodule Spire.Content.BoardGame.Cards.PommelStrike do
  @moduledoc "Pommel Strike and upgrade; printed-card verification pending."
  alias Spire.{Card, Effect, Program, Quantity, Target}
  def base, do: definition("BGPommel Strike", 1, upgrade: upgraded())
  def upgraded, do: definition("BGPommel Strike+", 2, [])
  def definitions, do: [base(), upgraded()]

  defp definition(key, draw, options) do
    own = Target.relative(:self)

    Card.new(
      key,
      Quantity.literal(:energy, 1),
      :attack,
      Program.sequence([
        Program.hits(own, [Target.relative(:target)], [Quantity.literal(:damage, 2)]),
        Effect.draw(own, Quantity.literal(:count, draw))
      ]),
      options ++ [target: :enemy, rarity: :common, character: :ironclad, contains_strike: true]
    )
  end
end
