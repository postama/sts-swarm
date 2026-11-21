defmodule Spire.Content.BoardGame.Cards.FlurryOfBlows do
  @moduledoc """
  Flurry of Blows and upgrade; Python cards/flurry_of_blows.py and pinned
  BGPurple/BGFlurryOfBlows.java at 6001b5c26cca103085d9cf36eb44b5f405c52cb9.
  Independent printed-card checks remain pending.
  """
  alias Spire.{Card, Condition, Program, Quantity, Target}
  def base, do: definition("BGFlurryOfBlows", 2, upgrade: upgraded())
  def upgraded, do: definition("BGFlurryOfBlows+", 3, [])
  def definitions, do: [base(), upgraded()]

  defp definition(key, changed_hits, options) do
    own = Target.relative(:self)

    changed =
      Condition.compare(
        :gt,
        Quantity.turn_stat(own, :stance_changes),
        Quantity.literal(:count, 0)
      )

    count =
      Quantity.conditional(
        changed,
        Quantity.literal(:count, changed_hits),
        Quantity.literal(:count, 1)
      )

    Card.new(
      key,
      Quantity.literal(:energy, 0),
      :attack,
      Program.hits(own, [Target.relative(:target)], [Quantity.literal(:damage, 1)], count),
      options ++ [target: :enemy, rarity: :common, character: :watcher]
    )
  end
end
