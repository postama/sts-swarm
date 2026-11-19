defmodule Spire.Content.BoardGame.Cards.Uppercut do
  @moduledoc """
  Uppercut and upgrade; pinned BGRed/BGUppercut.java at
  6001b5c26cca103085d9cf36eb44b5f405c52cb9 and Python cards/uppercut.py.
  Printed checks and Java upgraded-Weak action argument ambiguity remain pending.
  """
  alias Spire.{Card, Effect, Program, Quantity, Target}
  def base, do: definition("BGUppercut", 1, upgrade: upgraded())
  def upgraded, do: definition("BGUppercut+", 2, [])
  def definitions, do: [base(), upgraded()]

  defp definition(key, vulnerable, options) do
    target = Target.relative(:target)

    Card.new(
      key,
      Quantity.literal(:energy, 2),
      :attack,
      Program.sequence([
        Program.hits(Target.relative(:self), [target], [Quantity.literal(:damage, 3)]),
        Effect.apply_vulnerable(target, Quantity.literal(:vulnerable, vulnerable)),
        Effect.apply_weak(target, Quantity.literal(:weak, 1))
      ]),
      options ++ [target: :enemy, rarity: :rare, character: :ironclad]
    )
  end
end
