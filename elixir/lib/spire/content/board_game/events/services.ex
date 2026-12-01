defmodule Spire.Content.BoardGame.Events.Services do
  @moduledoc false
  import Spire.RunEventDefinition, only: [new: 2, new: 3, option: 2, option: 3, rule: 2, rule: 3]

  def definitions do
    [
      new("BGDrug Dealer", [
        option("drink_vial", [rule(:lose_hp, 1)], min_upgrades: 1, next_stage: "choose_upgrade"),
        option("test_subject", [rule(:lose_hp, 2)],
          min_transforms: 2,
          next_stage: "choose_transform"
        ),
        option("leave", []),
        option("choose_upgrade", [rule(:upgrade_cards, 1)], stage: "choose_upgrade"),
        option("choose_transform", [rule(:transform_cards, 2)], stage: "choose_transform")
      ]),
      new("BGBack to Basics", [
        option("remove", [rule(:remove_cards, 1)]),
        option("upgrade_starters", [
          rule(:upgrade_first, 1, card_tag: :starter_strike),
          rule(:upgrade_first, 1, card_tag: :starter_defend)
        ])
      ]),
      new("BGBeggar", [
        option("pay_and_purge", [rule(:lose_gold, 2), rule(:remove_cards, 1)], min_gold: 2),
        option("leave", [])
      ]),
      new("BGBonfire Elementals", [
        option("offer_card", [
          rule(:heal, 3, card_rarity: :uncommon),
          rule(:heal_full, 0, card_rarity: :rare),
          rule(:remove_cards, 1),
          rule(:lose_hp, 1, card_rarity: :curse)
        ])
      ]),
      new("BGThe Cleric", [
        option("heal", [rule(:lose_gold, 1), rule(:heal, 3)], min_gold: 1),
        option("upgrade", [rule(:lose_gold, 2), rule(:upgrade_cards, 1)], min_gold: 2),
        option("remove", [rule(:lose_gold, 3), rule(:remove_cards, 1)], min_gold: 3),
        option("leave", [])
      ]),
      new("BGDesigner", [
        option("adjustments", [rule(:lose_gold, 2), rule(:upgrade_cards, 1)],
          min_gold: 2,
          min_upgrades: 1
        ),
        option("cleanup", [rule(:lose_gold, 3), rule(:remove_cards, 1)],
          min_gold: 3,
          min_cards: 1
        ),
        option(
          "full_service",
          [rule(:lose_gold, 5), rule(:remove_cards, 1), rule(:upgrade_cards, 1)],
          min_gold: 5,
          min_upgrades: 1
        ),
        option("punched", [rule(:lose_hp, 1)])
      ]),
      new(
        "BGFalling",
        [
          option("lose_third", [rule(:remove_revealed, 1)], revealed_card_slot: 2),
          option("lose_second", [rule(:remove_revealed, 1)], revealed_card_slot: 1),
          option("lose_first", [rule(:remove_revealed, 1)], revealed_card_slot: 0),
          option("leave", [], no_removable_revealed: true)
        ],
        reveal_cards: 3
      ),
      new("BGGolden Wing", [
        option("purge", [rule(:damage, 2), rule(:remove_cards, 1)]),
        option("gold", [rule(:gain_gold, 2)])
      ]),
      new("BGLiving Wall", [
        option("forget", [rule(:remove_cards, 1)]),
        option("change", [rule(:transform_cards, 1)]),
        option("grow", [rule(:upgrade_cards, 1)], min_upgrades: 1)
      ]),
      new("BGPurificationShrine", [
        option("pray", [rule(:remove_cards, 1)]),
        option("cleanse", [rule(:remove_curses, 0)]),
        option("leave", [])
      ]),
      new("BGTransmorgrifier", [
        option("transform_one", [], next_stage: "choose_one"),
        option("transform_two_and_curse", [rule(:gain_curses, 1)], next_stage: "choose_two"),
        option("choose_one", [rule(:transform_cards, 1)], stage: "choose_one"),
        option("choose_two", [rule(:transform_cards, 2)], stage: "choose_two")
      ]),
      new("BGUpgrade Shrine", [
        option("pray", [rule(:upgrade_cards, 1)], min_upgrades: 1),
        option("sacrifice", [rule(:lose_hp, 2), rule(:random_upgrade, 2)])
      ])
    ]
  end
end
