defmodule Spire.Content.BoardGame.Cards.CutThroughFate do
  @moduledoc """
  Cut Through Fate and upgrade; Python cards/cut_through_fate.py, imported localization
  and pinned BGPurple/BGCutThroughFate.java at 6001b5c26cca103085d9cf36eb44b5f405c52cb9.
  Independent printed-card inspection remains pending.
  """
  alias Spire.{Card, Effect, Program, Quantity, Scry, Target}
  def base, do: definition("BGCutThroughFate", 1, 2, upgrade: upgraded())
  def upgraded, do: definition("BGCutThroughFate+", 2, 3, [])
  def definitions, do: [base(), upgraded()]

  defp definition(key, damage, scry, options) do
    own = Target.relative(:self)

    Card.new(
      key,
      Quantity.literal(:energy, 1),
      :attack,
      Program.sequence([
        Program.hits(own, [Target.relative(:target)], [Quantity.literal(:damage, damage)]),
        Scry.new(own, Quantity.literal(:count, scry)),
        Effect.draw(own, Quantity.literal(:count, 1))
      ]),
      options ++ [target: :enemy, rarity: :common, character: :watcher]
    )
  end
end
