defmodule Spire.Content.BoardGame.Cards.Bash do
  @moduledoc """
  Bash and upgrade, from pinned BGRed/BGBash.java at
  6001b5c26cca103085d9cf36eb44b5f405c52cb9 and Python cards/bash.py.
  Independent printed card checks remain pending.
  """
  alias Spire.{Card, Effect, Program, Quantity, Target}
  def base, do: definition("BGBash", 2, upgrade: upgraded())
  def upgraded, do: definition("BGBash+", 4, [])
  def definitions, do: [base(), upgraded()]

  defp definition(key, damage, options) do
    own = Target.relative(:self)
    target = Target.relative(:target)

    Card.new(
      key,
      Quantity.literal(:energy, 2),
      :attack,
      Program.sequence([
        Program.hits(own, [target], [Quantity.literal(:damage, damage)]),
        Effect.apply_vulnerable(target, Quantity.literal(:vulnerable, 1))
      ]),
      options ++ [target: :enemy, rarity: :basic, character: :ironclad]
    )
  end
end
