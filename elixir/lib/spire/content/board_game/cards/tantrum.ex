defmodule Spire.Content.BoardGame.Cards.Tantrum do
  @moduledoc """
  Tantrum and upgrade; Python cards/tantrum.py and pinned BGPurple/BGTantrum.java
  at 6001b5c26cca103085d9cf36eb44b5f405c52cb9. The Rushdown ordering is official rulebook v2.30 p.18.
  Independent printed base/upgrade checks remain pending.
  """
  alias Spire.{Card, CardMove, CardRef, Program, Quantity, StanceChange, Target}
  def base, do: definition("BGTantrum", [2], upgrade: upgraded())
  def upgraded, do: definition("BGTantrum+", [1, 1], [])
  def definitions, do: [base(), upgraded()]

  defp definition(key, hits, options) do
    own = Target.relative(:self)

    Card.new(
      key,
      Quantity.literal(:energy, 1),
      :attack,
      Program.sequence([
        Program.hits(
          own,
          [Target.relative(:target)],
          Enum.map(hits, &Quantity.literal(:damage, &1))
        ),
        StanceChange.new(own, :wrath),
        CardMove.new(own, CardRef.relative(:source), :playing, :draw)
      ]),
      options ++ [target: :enemy, rarity: :uncommon, character: :watcher]
    )
  end
end
