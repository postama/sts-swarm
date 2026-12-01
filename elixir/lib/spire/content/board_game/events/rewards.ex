defmodule Spire.Content.BoardGame.Events.Rewards do
  @moduledoc false
  import Spire.RunEventDefinition,
    only: [lock_relic_activation: 1, new: 2, new: 3, option: 2, option: 3, rule: 2, rule: 3]

  def definitions do
    [
      new("BGBig Fish", [
        option("banana", [rule(:heal, 2)]),
        option("donut", [rule(:upgrade_first, 1, card_tag: :starter_strike)]),
        option("box", [rule(:draw_curse, 1), rule(:gain_relic, 1), rule(:apply_drawn_curse, 1)]),
        option("remove_strike", [rule(:remove_tag, 1, card_tag: :starter_strike)])
      ]),
      new("BGCursed Tome", [
        option("curse_and_rare_offer", [rule(:gain_curses, 1), rule(:rare_offer, 3)]),
        option("rare_card", [rule(:lose_hp, 2), rule(:gain_rare, 1)]),
        option("normal_pack", [rule(:lose_hp, 1), rule(:normal_packs, 1)])
      ]),
      new(
        "BGFaceTrader",
        [
          option("trade", [rule(:gain_relic, 1)], next_stage: "surrender"),
          option("give", [rule(:pay_relic, 1)], min_relics: 1, stage: "surrender")
        ]
      )
      |> lock_relic_activation(),
      new(
        "BGForgottenAltar",
        [
          option("offer_relic", [rule(:take_revealed_relic, 1), rule(:gain_relic, 1)],
            min_relics: 1
          ),
          option("shed_blood", [rule(:lose_hp, 2)]),
          option("smash", [rule(:gain_curses, 1)])
        ],
        select_relic: :visible
      )
      |> lock_relic_activation(),
      new("BGGolden Idol", [
        option("take", [rule(:gain_relic, 1), rule(:damage, 1)]),
        option("leave", [])
      ]),
      new("BGGolden Shrine", [
        option("pray", [rule(:gain_gold, 2)]),
        option("desecrate", [rule(:gain_gold, 7), rule(:gain_curses, 1)])
      ]),
      new("BGKnowing Skull", [
        option("ask", [], next_stage: "first"),
        option("first_potion", [rule(:lose_hp, 1), rule(:gain_potions, 1)],
          stage: "first",
          next_stage: "after_potion"
        ),
        option("first_gold", [rule(:lose_hp, 1), rule(:gain_gold, 3)],
          stage: "first",
          next_stage: "after_gold"
        ),
        option("first_card", [rule(:lose_hp, 1), rule(:normal_offer, 3)],
          stage: "first",
          next_stage: "after_card"
        ),
        option("after_potion_gold", [rule(:lose_hp, 1), rule(:gain_gold, 3)],
          stage: "after_potion"
        ),
        option("after_potion_card", [rule(:lose_hp, 1), rule(:normal_offer, 3)],
          stage: "after_potion"
        ),
        option("after_potion_leave", [], stage: "after_potion"),
        option("after_gold_potion", [rule(:lose_hp, 1), rule(:gain_potions, 1)],
          stage: "after_gold"
        ),
        option("after_gold_card", [rule(:lose_hp, 1), rule(:normal_offer, 3)],
          stage: "after_gold"
        ),
        option("after_gold_leave", [], stage: "after_gold"),
        option("after_card_potion", [rule(:lose_hp, 1), rule(:gain_potions, 1)],
          stage: "after_card"
        ),
        option("after_card_gold", [rule(:lose_hp, 1), rule(:gain_gold, 3)], stage: "after_card"),
        option("after_card_leave", [], stage: "after_card")
      ]),
      new(
        "BGNloth",
        [
          option("give_relic", [rule(:take_hidden_relic, 1), rule(:rare_offer, 3)],
            min_relics: 1
          ),
          option("give_potion", [rule(:pay_potion, 1), rule(:gain_rare, 1)], min_potions: 1),
          option("leave", [])
        ],
        select_relic: :hidden
      )
      |> lock_relic_activation(),
      new("BGANoteForYourself", [
        option("continue", [], next_stage: "color"),
        option("ironclad", [rule(:normal_offer, 3, character: :ironclad)],
          stage: "color",
          excluded_character: :ironclad
        ),
        option("silent", [rule(:normal_offer, 3, character: :silent)],
          stage: "color",
          excluded_character: :silent
        ),
        option(
          "defect",
          [
            rule(:equip, 1, relic: "BGPrismaticShard"),
            rule(:normal_offer, 3, character: :defect)
          ],
          stage: "color",
          excluded_character: :defect
        ),
        option("watcher", [rule(:normal_offer, 3, character: :watcher)],
          stage: "color",
          excluded_character: :watcher
        )
      ]),
      new("BGSecretPortal", [
        option("take_portal", [rule(:equip, 1, relic: "BGSecretPortalRelic")])
      ]),
      new("BGSensoryStone", [
        option("one_memory", [rule(:colorless_packs, 1)]),
        option("two_memories", [rule(:colorless_packs, 2), rule(:lose_hp, 2)])
      ]),
      new("BGThe Library", [
        option("read", [rule(:normal_offer, 5)]),
        option("sleep", [rule(:heal, 3)])
      ]),
      new(
        "BGTheMoaiHead",
        [
          option("offer_relic", [rule(:trade_relic, 1)], min_relics: 1),
          option("heal", [rule(:heal_full, 0), rule(:lose_hp, 2)])
        ]
      )
      |> lock_relic_activation(),
      new("BGTombRedMask", [
        option("pay", [rule(:lose_all_gold, 0), rule(:gain_relic, 1)]),
        option("wear_mask", [rule(:gain_gold, 6)], required_relic: "BGRedMask"),
        option("leave", [])
      ]),
      new(
        "BGWeMeetAgain",
        [
          option("give_gold", [rule(:lose_gold, 4), rule(:gain_relic, 1)], min_gold: 4),
          option("give_relic", [rule(:pay_relic, 1), rule(:gain_relic, 1)], min_relics: 1),
          option("give_card", [
            rule(:remove_cards, 1, rarities: [:uncommon, :rare]),
            rule(:gain_relic, 1)
          ]),
          option("leave", [])
        ]
      )
      |> lock_relic_activation(),
      new("BGWindingHalls", [
        option("embrace_madness", [rule(:gain_normal, 2)]),
        option("writhe", [rule(:heal, 3), rule(:gain_curses, 1)]),
        option("hp", [rule(:lose_hp, 2)])
      ]),
      new("BGThe Woman in Blue", [
        option("buy_one", [rule(:lose_gold, 2), rule(:gain_potions, 1)], min_gold: 2),
        option("buy_two", [rule(:lose_gold, 3), rule(:gain_potions, 2)], min_gold: 3),
        option("leave", [rule(:lose_hp, 1)])
      ]),
      new("BGWorldOfGoop", [
        option("gather_gold", [rule(:damage, 2), rule(:gain_gold, 3)]),
        option("gain_relic", [rule(:gain_relic, 1), rule(:gain_curses, 1)]),
        option("leave", [rule(:lose_gold, 1)])
      ])
    ]
  end
end
