defmodule Spire.Content.BoardGame.Cards.Clothesline do
  @moduledoc """
  Clothesline and upgrade; pinned BGRed/BGClothesline.java at
  6001b5c26cca103085d9cf36eb44b5f405c52cb9 and Python cards/clothesline.py.
  Independent printed checks remain pending.
  """
  alias Spire.{Card, Effect, Program, Quantity, Target}
  def base, do: definition("BGClothesline", 3, upgrade: upgraded())
  def upgraded, do: definition("BGClothesline+", 4, [])
  def definitions, do: [base(), upgraded()]

  defp definition(key, damage, options) do
    target = Target.relative(:target)

    Card.new(
      key,
      Quantity.literal(:energy, 2),
      :attack,
      Program.sequence([
        Program.hits(Target.relative(:self), [target], [Quantity.literal(:damage, damage)]),
        Effect.apply_weak(target, Quantity.literal(:weak, 1))
      ]),
      options ++ [target: :enemy, rarity: :common, character: :ironclad]
    )
  end
end
