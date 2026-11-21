defmodule Spire.Content.BoardGame.Cards.FlurryOfBlows do
  @moduledoc "Flurry of Blows and upgrade; printed-card verification pending."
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
