defmodule Spire.QuickStart do
  @moduledoc "Sequential solo Quick Start rows from the board-game rulebook."
  import Spire.RunEventDefinition, only: [rule: 2]

  @rows %{
    city: %{
      gold: 6,
      cards: 4,
      rolls: 1,
      relics: 2,
      rares: 1,
      bosses: 1,
      later: 0,
      removes: 0,
      upgrades: 2
    },
    beyond: %{
      gold: 7,
      cards: 4,
      rolls: 3,
      relics: 4,
      rares: 2,
      bosses: 2,
      later: 3,
      removes: 1,
      upgrades: 4
    },
    ending: %{
      gold: 10,
      cards: 5,
      rolls: 5,
      relics: 6,
      rares: 2,
      bosses: 2,
      later: 5,
      removes: 2,
      upgrades: 6
    }
  }

  def rules(region) do
    row = Map.fetch!(@rows, region)

    [rule(:gain_gold, row.gold), rule(:normal_packs, row.cards), rule(:optional_transform, 1)] ++
      List.duplicate(rule(:quick_roll, 6), row.rolls) ++
      [rule(:gain_potions, 1), rule(:relic_offer, row.relics)] ++
      List.duplicate(rule(:rare_offer, 3), row.rares) ++
      [
        rule(:boss_offer, row.bosses),
        rule(:normal_packs, row.later),
        rule(:optional_remove, row.removes),
        rule(:optional_upgrade, row.upgrades)
      ]
  end

  def face(1), do: [rule(:relic_offer, 1)]
  def face(2), do: [rule(:optional_transform, 1)]
  def face(3), do: [rule(:gain_gold, 1), rule(:normal_offer, 3)]
  def face(4), do: [rule(:gain_gold, 2), rule(:gain_potions, 1)]
  def face(5), do: [rule(:optional_upgrade, 1)]
  def face(6), do: [rule(:optional_remove, 1)]
end
