defmodule Spire.Content.BoardGame.Cards.Clash do
  @moduledoc """
  Clash and upgrade; pinned BGRed/BGClash.java at
  6001b5c26cca103085d9cf36eb44b5f405c52cb9 and Python cards/clash.py.
  Independent printed checks remain pending.
  """
  alias Spire.{Card, CardFilter, Program, Quantity, Target}
  def base, do: definition("BGClash", 3, upgrade: upgraded())
  def upgraded, do: definition("BGClash+", 4, [])
  def definitions, do: [base(), upgraded()]

  defp definition(key, damage, options) do
    Card.new(
      key,
      Quantity.literal(:energy, 0),
      :attack,
      Program.hits(Target.relative(:self), [Target.relative(:target)], [
        Quantity.literal(:damage, damage)
      ]),
      options ++
        [
          target: :enemy,
          rarity: :uncommon,
          character: :ironclad,
          other_hand_filter: CardFilter.kind(:attack)
        ]
    )
  end
end
