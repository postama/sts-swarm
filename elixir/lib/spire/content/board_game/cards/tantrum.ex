defmodule Spire.Content.BoardGame.Cards.Tantrum do
  @moduledoc "Tantrum and upgrade (Rushdown ordering per rulebook v2.30 p.18); printed-card verification pending."
  alias Spire.{Card, CardMove, CardRef, Program, Quantity, StanceChange, Target}
  def base, do: definition("BGTantrum", 2, 1, upgrade: upgraded())
  def upgraded, do: definition("BGTantrum+", 1, 2, [])
  def definitions, do: [base(), upgraded()]

  defp definition(key, damage, count, options) do
    own = Target.relative(:self)

    Card.new(
      key,
      Quantity.literal(:energy, 1),
      :attack,
      Program.sequence([
        Program.hits(
          own,
          [Target.relative(:target)],
          [Quantity.literal(:damage, damage)],
          Quantity.literal(:count, count)
        ),
        StanceChange.new(own, :wrath),
        CardMove.new(own, CardRef.relative(:source), :playing, :draw)
      ]),
      options ++ [target: :enemy, rarity: :uncommon, character: :watcher]
    )
  end
end
