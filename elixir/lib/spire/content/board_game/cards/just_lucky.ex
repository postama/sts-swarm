defmodule Spire.Content.BoardGame.Cards.JustLucky do
  @moduledoc """
  Just Lucky and upgrade; Python cards/just_lucky.py, imported localization and pinned
  BGPurple/BGJustLucky.java at 6001b5c26cca103085d9cf36eb44b5f405c52cb9.
  Independent printed-card inspection remains pending.
  """
  alias Spire.{Card, Condition, Effect, Program, Quantity, Scry, Target}
  def base, do: definition("BGJustLucky", 1, 1, upgrade: upgraded())
  def upgraded, do: definition("BGJustLucky+", 2, 2, [])
  def definitions, do: [base(), upgraded()]

  defp definition(key, damage, scry, options) do
    own = Target.relative(:self)
    low = Condition.compare(:lte, Quantity.shared(:die_face), Quantity.literal(:die_face, 3))

    Card.new(
      key,
      Quantity.literal(:energy, 0),
      :attack,
      Program.sequence([
        Program.hits(own, [Target.relative(:target)], [Quantity.literal(:damage, damage)]),
        Program.conditional(
          Condition.die_rolled(),
          Program.conditional(
            low,
            Scry.new(own, Quantity.literal(:count, scry)),
            Effect.gain_block(own, Quantity.literal(:block, 1))
          )
        )
      ]),
      options ++ [target: :enemy, rarity: :common, character: :watcher]
    )
  end
end
