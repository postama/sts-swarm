defmodule Spire.Content.BoardGame.Cards.Halt do
  @moduledoc """
  Halt and upgrade; Python cards/halt.py and pinned BGPurple/BGHalt.java plus
  actions/BGHaltAction.java at 6001b5c26cca103085d9cf36eb44b5f405c52cb9.
  Independent printed-card and passive Block-modifier checks remain pending.
  """
  alias Spire.{Card, Condition, Effect, Program, Quantity, Target}
  def base, do: definition("BGHalt", 1, upgrade: upgraded())
  def upgraded, do: definition("BGHalt+", 2, [])
  def definitions, do: [base(), upgraded()]

  defp definition(key, bonus, options) do
    own = Target.relative(:self)

    Card.new(
      key,
      Quantity.literal(:energy, 0),
      :skill,
      Program.sequence([
        Effect.gain_block(own, Quantity.literal(:block, 1)),
        Program.conditional(
          Condition.stance_is(own, :wrath),
          Effect.gain_block(own, Quantity.literal(:block, bonus))
        )
      ]),
      options ++ [rarity: :common, character: :watcher]
    )
  end
end
