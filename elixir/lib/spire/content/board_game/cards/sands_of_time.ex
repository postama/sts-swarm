defmodule Spire.Content.BoardGame.Cards.SandsOfTime do
  @moduledoc "Sands of Time and upgrade; printed-card verification pending."
  alias Spire.{Card, CardFilter, Program, Quantity, Target}
  def base, do: definition("BGSandsOfTime", 2, upgrade: upgraded())
  def upgraded, do: definition("BGSandsOfTime+", 3, [])
  def definitions, do: [base(), upgraded()]

  defp definition(key, multiplier, options) do
    own = Target.relative(:self)

    damage =
      Quantity.add(
        Quantity.literal(:damage, 3),
        Quantity.as(:damage, Quantity.scale(Quantity.saved(:count), multiplier))
      )

    body =
      Program.snapshot_card_count(
        own,
        :hand,
        CardFilter.flag(:retain),
        Program.hits(own, [Target.relative(:target)], [damage])
      )

    Card.new(
      key,
      Quantity.literal(:energy, 2),
      :attack,
      body,
      options ++ [target: :enemy, retain: true, rarity: :uncommon, character: :watcher]
    )
  end
end
