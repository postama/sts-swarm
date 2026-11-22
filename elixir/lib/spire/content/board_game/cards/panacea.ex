defmodule Spire.Content.BoardGame.Cards.Panacea do
  @moduledoc "Panacea and upgrade; Python/imported text reference, fresh printed check pending."
  alias Spire.{Card, Quantity, Target, Effect, Program}
  def base, do: definition("BGPanacea", upgrade: upgraded())
  def upgraded, do: definition("BGPanacea+", [])
  def definitions, do: [base(), upgraded()]

  defp definition(key, options) do
    own = Target.relative(:self)

    Card.new(
      key,
      Quantity.literal(:energy, 0),
      :skill,
      Program.sequence([
        Effect.remove_weak(own, Quantity.resource(own, :weak)),
        Effect.remove_vulnerable(own, Quantity.resource(own, :vulnerable))
      ]),
      options ++ [destination: :exhaust, retain: true, rarity: :uncommon]
    )
  end
end
