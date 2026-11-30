defmodule Spire.Content.BoardGame.Monsters.City do
  @moduledoc false
  alias Spire.{EnemyDefinition, EnemyPattern}
  import Spire.Content.BoardGame.Monsters.Actions
  alias Spire.Content.BoardGame.Powers.Barricade
  alias Spire.{PowerChange, Quantity, Target}
  alias Spire.Program
  alias Spire.Content.BoardGame.Cards.Dazed

  def definitions do
    [
      EnemyDefinition.new(
        "BGChosen",
        14,
        EnemyPattern.new(
          script: [
            move([hit([1], :party), status(Dazed.base(), 1, :draw_top, :party)]),
            move([hit([3]), status(Dazed.base(), 2, :draw_top, :row)]),
            move([hit([5]), strength(1)])
          ],
          loop_start: 1
        )
      ),
      EnemyDefinition.new(
        "BGChosen_hp16",
        16,
        EnemyPattern.new(
          script: [
            move([hit([1], :party), status(Dazed.base(), 1, :draw_top, :party)]),
            move([hit([3]), status(Dazed.base(), 2, :draw_top, :row)]),
            move([hit([5]), strength(1)])
          ],
          loop_start: 1
        )
      ),
      EnemyDefinition.new(
        "BGHealer_H2S",
        12,
        EnemyPattern.new(
          die_moves: [
            move([heal(3, :all_enemies)], faces: [1, 2]),
            move([hit([2]), weak(1)], faces: [3, 4]),
            move([strength(1, :all_enemies)], faces: [5, 6], acts_last: true)
          ]
        ),
        traits: [:guarded_ally]
      ),
      EnemyDefinition.new(
        "BGHealer_2SH",
        12,
        EnemyPattern.new(
          die_moves: [
            move([hit([2]), weak(1)], faces: [1, 2]),
            move([strength(1, :all_enemies)], faces: [3, 4], acts_last: true),
            move([heal(3, :all_enemies)], faces: [5, 6])
          ]
        ),
        traits: [:guarded_ally]
      ),
      EnemyDefinition.new(
        "BGSlaverBoss",
        13,
        EnemyPattern.new(script: [move([hit([1], :party), strength(1)])])
      ),
      EnemyDefinition.new(
        "BGSlaverBoss_a1",
        13,
        EnemyPattern.new(
          script: [
            move([hit([1], :party)]),
            move([status(Dazed.base(), 2, :draw_top, :party), strength(1)])
          ]
        )
      ),
      EnemyDefinition.new(
        "BGSlaverBoss_a2",
        15,
        EnemyPattern.new(
          script: [
            move([hit([1], :party)]),
            move([status(Dazed.base(), 2, :draw_top, :party), strength(1)])
          ]
        )
      ),
      EnemyDefinition.new(
        "BGSlaverBoss_a12",
        16,
        EnemyPattern.new(
          script: [move([status(Dazed.base(), 1, :draw_top, :party), strength(1)])]
        )
      ),
      EnemyDefinition.new(
        "BGSnakePlant",
        17,
        EnemyPattern.new(
          die_moves: [move([hit([3, 2])], faces: [1, 2, 3, 4]), move([weak(2)], faces: [5, 6])]
        )
      ),
      EnemyDefinition.new(
        "BGSnakePlant_A7",
        17,
        EnemyPattern.new(
          die_moves: [
            move([hit([3]), hit([2], :party)], faces: [1, 2, 3, 4]),
            move([weak(2)], faces: [5, 6])
          ]
        )
      ),
      EnemyDefinition.new(
        "BGSerpent",
        28,
        EnemyPattern.new(
          script: [move([])],
          die_moves: [
            move([hit([2]), hit([3], :party)], faces: [1, 2, 3]),
            move([hit([4]), hit([2], :party)], faces: [4, 5, 6])
          ]
        )
      ),
      EnemyDefinition.new(
        "BGSphericGuardian",
        5,
        EnemyPattern.new(
          script: [move([hit([2]), block(5)]), move([hit([5])])],
          loop_start: 0,
          setup:
            Program.sequence([
              PowerChange.new(
                :apply_power,
                Target.relative(:self),
                Barricade.definition(),
                Quantity.literal(:count, 1)
              ),
              block(10)
            ])
        )
      ),
      EnemyDefinition.new("BGTorchHead", 9, hit([1]))
    ]
  end
end
