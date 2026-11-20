defmodule Spire.Content.BoardGame.Cards.Perseverance do
  @moduledoc """
  Perseverance and upgrade; Python cards/perseverance.py and pinned
  BGPurple/BGPerseverance.java at 6001b5c26cca103085d9cf36eb44b5f405c52cb9.
  Independent printed-card checks, passive modifiers and Play Twice interactions remain pending.
  """
  alias Spire.{Card, Condition, Effect, Program, Quantity, Target}
  def base, do: definition("BGPerseverance", 1, upgrade: upgraded())
  def upgraded, do: definition("BGPerseverance+", 2, [])
  def definitions, do: [base(), upgraded()]

  defp definition(key, block, options) do
    own = Target.relative(:self)

    retained =
      Condition.compare(
        :gt,
        Quantity.played_card(:retained_last_turn),
        Quantity.literal(:count, 0)
      )

    body =
      Program.sequence([
        Effect.gain_block(own, Quantity.literal(:block, block)),
        Program.conditional(retained, Effect.gain_block(own, Quantity.literal(:block, 2)))
      ])

    Card.new(
      key,
      Quantity.literal(:energy, 1),
      :skill,
      body,
      options ++ [retain: true, rarity: :uncommon, character: :watcher]
    )
  end
end
