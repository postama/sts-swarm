defmodule Spire.Content.BoardGame.Cards.WindmillStrike do
  @moduledoc """
  Windmill Strike and upgrade; Python cards/windmill_strike.py and pinned
  BGPurple/BGWindmillStrike.java at 6001b5c26cca103085d9cf36eb44b5f405c52cb9.
  Independent printed-card checks and Play Twice interactions remain pending.
  """
  alias Spire.{Card, Condition, Program, Quantity, Target}
  def base, do: definition("BGWindmillStrike", 3, upgrade: upgraded())
  def upgraded, do: definition("BGWindmillStrike+", 5, [])
  def definitions, do: [base(), upgraded()]

  defp definition(key, bonus, options) do
    retained =
      Condition.compare(
        :gt,
        Quantity.played_card(:retained_last_turn),
        Quantity.literal(:count, 0)
      )

    damage =
      Quantity.add(
        Quantity.literal(:damage, 2),
        Quantity.conditional(
          retained,
          Quantity.literal(:damage, bonus),
          Quantity.literal(:damage, 0)
        )
      )

    Card.new(
      key,
      Quantity.literal(:energy, 2),
      :attack,
      Program.hits(Target.relative(:self), [Target.relative(:target)], [damage]),
      options ++
        [
          target: :enemy,
          retain: true,
          contains_strike: true,
          rarity: :uncommon,
          character: :watcher
        ]
    )
  end
end
