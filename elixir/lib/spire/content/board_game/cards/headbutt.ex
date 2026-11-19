defmodule Spire.Content.BoardGame.Cards.Headbutt do
  @moduledoc """
  Headbutt and upgrade; pinned BGRed/BGHeadbutt.java at
  6001b5c26cca103085d9cf36eb44b5f405c52cb9 and Python cards/headbutt.py.
  Independent printed checks remain pending.
  """
  alias Spire.{Card, CardMove, CardRef, ChooseCards, Program, Quantity, Target}
  def base, do: definition("BGHeadbutt", 2, upgrade: upgraded())
  def upgraded, do: definition("BGHeadbutt+", 3, [])
  def definitions, do: [base(), upgraded()]

  defp definition(key, damage, options) do
    own = Target.relative(:self)
    one = Quantity.literal(:count, 1)

    Card.new(
      key,
      Quantity.literal(:energy, 1),
      :attack,
      Program.sequence([
        Program.hits(own, [Target.relative(:target)], [Quantity.literal(:damage, damage)]),
        ChooseCards.new(
          own,
          :discard,
          one,
          one,
          CardMove.new(own, CardRef.relative(:chosen), :discard, :draw)
        )
      ]),
      options ++ [target: :enemy, rarity: :uncommon, character: :ironclad]
    )
  end
end
