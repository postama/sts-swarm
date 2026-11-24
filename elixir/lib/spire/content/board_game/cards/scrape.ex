defmodule Spire.Content.BoardGame.Cards.Scrape do
  @moduledoc false
  alias Spire.{Card, CardEconomy, CardMove, CardRef, Program, Quantity, Target}

  def base,
    do:
      Card.new(
        "BGScrape",
        Quantity.literal(:energy, 1),
        :attack,
        Program.sequence([
          Program.hits(Target.relative(:self), [Target.relative(:target)], [
            Quantity.literal(:damage, 2)
          ]),
          CardEconomy.on_top_cost(
            Target.relative(:self),
            Quantity.literal(:energy, 0),
            CardMove.new(Target.relative(:self), CardRef.relative(:chosen), :discard, :hand)
          )
        ]),
        upgrade: upgraded(),
        target: :enemy,
        rarity: :common,
        character: :defect
      )

  def upgraded,
    do:
      Card.new(
        "BGScrape+",
        Quantity.literal(:energy, 1),
        :attack,
        Program.sequence([
          Program.hits(Target.relative(:self), [Target.relative(:target)], [
            Quantity.literal(:damage, 3)
          ]),
          CardEconomy.on_top_cost(
            Target.relative(:self),
            Quantity.literal(:energy, 0),
            CardMove.new(Target.relative(:self), CardRef.relative(:chosen), :discard, :hand)
          )
        ]),
        target: :enemy,
        rarity: :common,
        character: :defect
      )

  def definitions, do: [base(), upgraded()]
end
