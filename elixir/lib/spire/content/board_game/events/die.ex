defmodule Spire.Content.BoardGame.Events.Die do
  @moduledoc false
  import Spire.RunEventDefinition,
    only: [lock_relic_activation: 1, new: 2, new: 3, option: 2, option: 3, rule: 2, rule: 3]

  alias Spire.EncounterReward

  def definitions do
    [
      new("BGAccursed Blacksmith", [
        option("forge", [rule(:lose_hp, 2), rule(:upgrade_cards, 1)], min_upgrades: 1),
        option("rummage", [rule(:gain_relic, 1)], next_stage: "roll"),
        option("roll", [rule(:roll, 4)], stage: "roll", next_stage: "result"),
        option("claim", [rule(:gain_curses, 1, die_success: false)], stage: "result"),
        option("use_gamblers_brew", [rule(:pay_potion, 1)],
          stage: "result",
          die_success: false,
          required_potion: "BGGamblersBrew"
        )
      ]),
      new(
        "BGDeadAdventurer",
        [
          option("search", [rule(:roll, 6)], next_stage: "result"),
          option("leave_initial", []),
          option("fight", [],
            stage: "result",
            die_faces: [1, 2],
            encounter: :elite,
            combat_reward: %EncounterReward{key: "Dead Adventurer Elite", gold: 2, relic: true}
          ),
          option("take_gold", [rule(:gain_gold, 2)], stage: "result", die_faces: [3, 4]),
          option("take_relic", [rule(:gain_relic, 1)], stage: "result", die_faces: [5, 6]),
          option("use_gamblers_brew", [rule(:pay_potion, 1)],
            stage: "result",
            next_stage: "brew",
            required_potion: "BGGamblersBrew"
          ),
          option("brew_fight", [],
            stage: "brew",
            encounter: :elite,
            combat_reward: %EncounterReward{key: "Dead Adventurer Elite", gold: 2, relic: true}
          ),
          option("brew_gold", [rule(:gain_gold, 2)], stage: "brew"),
          option("brew_relic", [rule(:gain_relic, 1)], stage: "brew")
        ],
        first_floor_skip: true,
        first_skip_option: "leave_initial"
      ),
      new("BGWheel of Change", [
        option("spin", [rule(:roll, 6)], next_stage: "result"),
        option("take_1", [rule(:gain_gold, 4)], stage: "result", die_faces: [1]),
        option("take_2", [rule(:relic_offer, 1)], stage: "result", die_faces: [2]),
        option("take_3", [rule(:heal_full, 0)], stage: "result", die_faces: [3]),
        option("take_4", [rule(:gain_curses, 1)], stage: "result", die_faces: [4]),
        option("take_5", [rule(:remove_cards, 1)], stage: "result", die_faces: [5]),
        option("take_6", [rule(:lose_hp, 2)], stage: "result", die_faces: [6]),
        option("use_gamblers_brew", [rule(:pay_potion, 1)],
          stage: "result",
          next_stage: "brew",
          required_potion: "BGGamblersBrew"
        ),
        option("brew_1", [rule(:gain_gold, 4)], stage: "brew"),
        option("brew_2", [rule(:relic_offer, 1)], stage: "brew"),
        option("brew_3", [rule(:heal_full, 0)], stage: "brew"),
        option("brew_4", [rule(:gain_curses, 1)], stage: "brew"),
        option("brew_5", [rule(:remove_cards, 1)], stage: "brew"),
        option("brew_6", [rule(:lose_hp, 2)], stage: "brew")
      ]),
      new("BGLab", [
        option(
          "search",
          [rule(:gain_potions, 1), rule(:roll, 4), rule(:gain_potions, 1, die_success: true)],
          next_stage: "finish"
        ),
        option("claim", [], stage: "finish"),
        option("use_gamblers_brew", [rule(:pay_potion, 1), rule(:gain_potions, 1)],
          stage: "finish",
          die_success: false,
          required_potion: "BGGamblersBrew"
        )
      ]),
      new("BGScrap Ooze", [
        option("reach", [rule(:lose_hp, 1), rule(:roll, 6)], next_stage: "result"),
        option("leave_initial", []),
        option("reach_again", [rule(:lose_hp, 1), rule(:roll, 6)],
          stage: "result",
          next_stage: "result",
          die_faces: [1, 2]
        ),
        option("leave", [], stage: "result", die_faces: [1, 2]),
        option("take_gold", [rule(:gain_gold, 2)], stage: "result", die_faces: [3, 4]),
        option("take_relic", [rule(:gain_relic, 1)], stage: "result", die_faces: [5, 6]),
        option("use_gamblers_brew", [rule(:pay_potion, 1)],
          stage: "result",
          next_stage: "brew",
          required_potion: "BGGamblersBrew"
        ),
        option("brew_gold", [rule(:gain_gold, 2)], stage: "brew"),
        option("brew_relic", [rule(:gain_relic, 1)], stage: "brew")
      ]),
      new(
        "BGTheJoust",
        [
          option("watch", [], next_stage: "wager"),
          option(
            "wager_gold",
            [rule(:lose_gold, 2), rule(:roll, 4), rule(:gain_gold, 6, die_success: true)],
            min_gold: 2,
            stage: "wager",
            next_stage: "result"
          ),
          option(
            "wager_relic",
            [rule(:pay_relic, 1), rule(:roll, 4), rule(:gain_gold, 6, die_success: true)],
            min_relics: 1,
            stage: "wager",
            next_stage: "result"
          ),
          option(
            "wager_potion",
            [rule(:pay_potion, 1), rule(:roll, 4), rule(:gain_gold, 6, die_success: true)],
            min_potions: 1,
            stage: "wager",
            next_stage: "result"
          ),
          option("leave", [], stage: "wager"),
          option("accept", [], stage: "result"),
          option("use_gamblers_brew", [rule(:pay_potion, 1), rule(:gain_gold, 6)],
            stage: "result",
            die_success: false,
            required_potion: "BGGamblersBrew"
          )
        ]
      )
      |> lock_relic_activation(),
      new("BGTheMausoleum", [
        option("rummage", [rule(:gain_relic, 1)], next_stage: "roll"),
        option("leave", []),
        option("roll", [rule(:roll, 4)], stage: "roll", next_stage: "result"),
        option("claim", [rule(:gain_curses, 1, die_success: false)], stage: "result"),
        option("use_gamblers_brew", [rule(:pay_potion, 1)],
          stage: "result",
          die_success: false,
          required_potion: "BGGamblersBrew"
        )
      ])
    ]
  end
end
