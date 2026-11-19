defmodule Spire.Content.BoardGame.Cards.BattleTrance do
  @moduledoc """
  Battle Trance and upgrade; pinned BGRed/BGBattleTrance.java at
  6001b5c26cca103085d9cf36eb44b5f405c52cb9 and Python cards/battle_trance.py.
  Printed checks and delegated NoDrawPower inspection remain pending.
  """
  alias Spire.{Card, DrawControl, Effect, Program, Quantity, Target}
  def base, do: definition("BGBattle Trance", 3, upgrade: upgraded())
  def upgraded, do: definition("BGBattle Trance+", 4, [])
  def definitions, do: [base(), upgraded()]

  defp definition(key, count, options) do
    own = Target.relative(:self)

    Card.new(
      key,
      Quantity.literal(:energy, 0),
      :skill,
      Program.sequence([
        Effect.draw(own, Quantity.literal(:count, count)),
        DrawControl.new(own, true)
      ]),
      options ++ [rarity: :uncommon, character: :ironclad]
    )
  end
end
