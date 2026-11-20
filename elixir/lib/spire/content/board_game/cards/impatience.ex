defmodule Spire.Content.BoardGame.Cards.Impatience do
  @moduledoc """
  Impatience and upgrade; Python cards/impatience.py and pinned
  BGColorless/BGImpatience.java at 6001b5c26cca103085d9cf36eb44b5f405c52cb9.
  Printed checks and external ConditionalDrawAction inspection remain pending.
  """
  alias Spire.{Card, CardFilter, Condition, Effect, Program, Quantity, Target}
  def base, do: definition("BGImpatience", 2, upgrade: upgraded())
  def upgraded, do: definition("BGImpatience+", 3, [])
  def definitions, do: [base(), upgraded()]

  defp definition(key, count, options) do
    own = Target.relative(:self)

    body =
      Program.snapshot_card_count(
        own,
        :hand,
        CardFilter.kind(:attack),
        Program.conditional(
          Condition.compare(:eq, Quantity.saved(:count), Quantity.literal(:count, 0)),
          Effect.draw(own, Quantity.literal(:count, count))
        )
      )

    Card.new(key, Quantity.literal(:energy, 0), :skill, body, options ++ [rarity: :uncommon])
  end
end
