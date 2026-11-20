defmodule Spire.Content.BoardGame.Cards.Rampage do
  @moduledoc """
  Rampage and upgrade; pinned BGRed/BGRampage.java and actions/BGRampageAction.java
  at 6001b5c26cca103085d9cf36eb44b5f405c52cb9 and Python cards/rampage.py.
  Independent printed checks remain pending.
  """
  alias Spire.{Card, CardMove, CardRef, ChooseCards, Program, Quantity, Target}
  def base, do: definition("BGRampage", false, upgrade: upgraded())
  def upgraded, do: definition("BGRampage+", true, [])
  def definitions, do: [base(), upgraded()]

  defp definition(key, exhaust, options) do
    own = Target.relative(:self)

    hit =
      Program.hits(own, [Target.relative(:target)], [
        Quantity.as(:damage, Quantity.resource(own, :exhaust_count))
      ])

    body =
      if exhaust do
        one = Quantity.literal(:count, 1)

        Program.sequence([
          ChooseCards.new(
            own,
            :hand,
            one,
            one,
            CardMove.new(own, CardRef.relative(:chosen), :hand, :exhaust)
          ),
          hit
        ])
      else
        hit
      end

    Card.new(
      key,
      Quantity.literal(:energy, 1),
      :attack,
      body,
      options ++ [target: :enemy, rarity: :uncommon, character: :ironclad]
    )
  end
end
