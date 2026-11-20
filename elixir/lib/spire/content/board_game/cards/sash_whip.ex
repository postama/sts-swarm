defmodule Spire.Content.BoardGame.Cards.SashWhip do
  @moduledoc """
  Sash Whip and upgrade; Python cards/sash_whip.py and pinned BGPurple/BGSashWhip.java
  plus actions/BGSashWhipAction.java at 6001b5c26cca103085d9cf36eb44b5f405c52cb9.
  Independent printed-card checks remain pending.
  """
  alias Spire.{Card, Condition, Effect, Program, Quantity, Target}
  def base, do: definition("BGSashWhip", 1, upgrade: upgraded())
  def upgraded, do: definition("BGSashWhip+", 2, [])
  def definitions, do: [base(), upgraded()]

  defp definition(key, weak, options) do
    own = Target.relative(:self)
    target = Target.relative(:target)

    body =
      Program.sequence([
        Program.hits(own, [target], [Quantity.literal(:damage, 2)]),
        Program.conditional(
          Condition.stance_is(own, :calm),
          Effect.apply_weak(target, Quantity.literal(:weak, weak))
        )
      ])

    Card.new(
      key,
      Quantity.literal(:energy, 1),
      :attack,
      body,
      options ++ [target: :enemy, rarity: :uncommon, character: :watcher]
    )
  end
end
