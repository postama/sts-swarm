defmodule Spire.Content.BoardGame.Cards.Feed do
  @moduledoc "Feed."
  alias Spire.{Card, DefeatBonus, Effect, Quantity, Target}
  def base, do: definition("BGFeed", 1, upgrade: upgraded())
  def upgraded, do: definition("BGFeed+", 2, [])
  def definitions, do: [base(), upgraded()]

  defp definition(key, strength, options) do
    own = Target.relative(:self)
    target = Target.relative(:target)
    benefit = Effect.gain_strength(own, Quantity.literal(:strength, strength))

    body =
      DefeatBonus.new(own, target, Quantity.literal(:damage, 3), benefit)

    Card.new(
      key,
      Quantity.literal(:energy, 1),
      :attack,
      body,
      options ++ [target: :enemy, destination: :exhaust, rarity: :rare, character: :ironclad]
    )
  end
end
