defmodule Spire.Content.BoardGame.Cards.FlyingSleeves do
  @moduledoc """
  Flying Sleeves and upgrade; Python cards/flying_sleeves.py and pinned
  BGPurple/BGFlyingSleeves.java at 6001b5c26cca103085d9cf36eb44b5f405c52cb9.
  Independent printed-card checks remain pending.
  """
  alias Spire.{Card, Program, Quantity, Target}
  def base, do: definition("BGFlyingSleeves", 2, upgrade: upgraded())
  def upgraded, do: definition("BGFlyingSleeves+", 3, [])
  def definitions, do: [base(), upgraded()]

  defp definition(key, count, options) do
    Card.new(
      key,
      Quantity.literal(:energy, 1),
      :attack,
      Program.hits(
        Target.relative(:self),
        [Target.relative(:target)],
        [Quantity.literal(:damage, 1)],
        Quantity.literal(:count, count)
      ),
      options ++ [target: :enemy, retain: true, rarity: :common, character: :watcher]
    )
  end
end
