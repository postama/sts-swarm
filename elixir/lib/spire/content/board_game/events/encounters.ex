defmodule Spire.Content.BoardGame.Events.Encounters do
  @moduledoc false
  import Spire.RunEventDefinition, only: [new: 2, new: 3, option: 2, option: 3, rule: 2]
  alias Spire.EncounterReward

  def definitions do
    [
      new("BGColosseum", [
        option("continue", [], next_stage: "fight"),
        option("warm_up", [],
          stage: "fight",
          encounter: :combat,
          combat_reward: %EncounterReward{key: "Colosseum Warm Up", gold: 0, relic: false}
        ),
        option("main_event", [],
          stage: "fight",
          encounter: :elite,
          combat_reward: %EncounterReward{key: "Colosseum Main Event", gold: 0, relic: true}
        )
      ]),
      new(
        "BGHallwayEncounter",
        [
          option("fight", [],
            encounter: :combat,
            combat_reward: %EncounterReward{key: "Hallway Encounter", gold: 0, relic: false}
          )
        ],
        first_floor_skip: true
      ),
      new("BGMerchantEncounter", [option("browse", [], opens_shop: true)],
        first_floor_skip: true
      ),
      new("BGMindBloom", [
        option("war", [],
          encounter: ["BoardGame:TheGuardian", "BoardGame:Hexaghost", "BoardGame:SlimeBoss"],
          combat_reward: %EncounterReward{key: "Mind Bloom Boss Battle", gold: 0, relic: true}
        ),
        option("awake", [rule(:lose_hp, 3), rule(:upgrade_cards, 2)], min_upgrades: 2),
        option("rich", [rule(:gain_gold, 5)]),
        option("healthy", [rule(:heal_full, 0), rule(:gain_curses, 1)])
      ])
    ]
  end
end
