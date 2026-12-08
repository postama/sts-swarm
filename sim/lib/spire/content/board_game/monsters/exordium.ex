defmodule Spire.Content.BoardGame.Monsters.Exordium do
  @moduledoc false
  alias Spire.{Condition, EnemyDefinition, EnemyPattern, Quantity, Target}
  import Spire.Content.BoardGame.Monsters.Actions
  alias Spire.Program
  alias Spire.Content.BoardGame.Cards.{Burn, Dazed, Slimed}

  def definitions do
    [
      EnemyDefinition.new(
        "BGAcidSlime_L_hard_4SW",
        12,
        EnemyPattern.new(
          die_moves: [
            move([hit([4])], faces: [1, 2]),
            move([hit([3]), status(Slimed.base(), 2, :discard, :row)], faces: [3, 4]),
            move([hit([1]), weak(2)], faces: [5, 6])
          ]
        )
      ),
      EnemyDefinition.new(
        "BGAcidSlime_L_hard_4SW_a10",
        12,
        EnemyPattern.new(
          die_moves: [
            move([hit([4])], faces: [1, 2]),
            move([hit([3]), status(Slimed.base(), 2, :discard, :row)], faces: [3, 4]),
            move([hit([1]), weak(2)], faces: [5, 6])
          ],
          setup: Program.sequence([strength(1)])
        )
      ),
      EnemyDefinition.new(
        "BGAcidSlime_L_hard_SW4",
        12,
        EnemyPattern.new(
          die_moves: [
            move([hit([3]), status(Slimed.base(), 2, :discard, :row)], faces: [1, 2]),
            move([hit([1]), weak(2)], faces: [3, 4]),
            move([hit([4])], faces: [5, 6])
          ]
        )
      ),
      EnemyDefinition.new(
        "BGAcidSlime_L_hard_SW4_a10",
        12,
        EnemyPattern.new(
          die_moves: [
            move([hit([3]), status(Slimed.base(), 2, :discard, :row)], faces: [1, 2]),
            move([hit([1]), weak(2)], faces: [3, 4]),
            move([hit([4])], faces: [5, 6])
          ],
          setup: Program.sequence([strength(1)])
        )
      ),
      EnemyDefinition.new(
        "BGAcidSlime_L_hard_W4S",
        12,
        EnemyPattern.new(
          die_moves: [
            move([hit([1]), weak(2)], faces: [1, 2]),
            move([hit([4])], faces: [3, 4]),
            move([hit([3]), status(Slimed.base(), 2, :discard, :row)], faces: [5, 6])
          ]
        )
      ),
      EnemyDefinition.new(
        "BGAcidSlime_L_hard_W4S_a10",
        12,
        EnemyPattern.new(
          die_moves: [
            move([hit([1]), weak(2)], faces: [1, 2]),
            move([hit([4])], faces: [3, 4]),
            move([hit([3]), status(Slimed.base(), 2, :discard, :row)], faces: [5, 6])
          ],
          setup: Program.sequence([strength(1)])
        )
      ),
      EnemyDefinition.new(
        "BGAcidSlime_M_CAL",
        5,
        EnemyPattern.new(
          die_moves: [
            move([hit([2]), status(Dazed.base(), 1, :draw_top, :row)], faces: [1, 2]),
            move([hit([2])], faces: [3, 4]),
            move([weak(1)], faces: [5, 6])
          ]
        )
      ),
      EnemyDefinition.new(
        "BGAcidSlime_M_LCA",
        5,
        EnemyPattern.new(
          die_moves: [
            move([weak(1)], faces: [1, 2]),
            move([hit([2]), status(Dazed.base(), 1, :draw_top, :row)], faces: [3, 4]),
            move([hit([2])], faces: [5, 6])
          ]
        )
      ),
      EnemyDefinition.new(
        "BGAcidSlime_M_ALC",
        5,
        EnemyPattern.new(
          die_moves: [
            move([hit([2])], faces: [1, 2]),
            move([weak(1)], faces: [3, 4]),
            move([hit([2]), status(Dazed.base(), 1, :draw_top, :row)], faces: [5, 6])
          ]
        )
      ),
      EnemyDefinition.new(
        "BGAcidSlime_M_LAC",
        5,
        EnemyPattern.new(
          die_moves: [
            move([weak(1)], faces: [1, 2]),
            move([hit([2])], faces: [3, 4]),
            move([hit([2]), status(Dazed.base(), 1, :draw_top, :row)], faces: [5, 6])
          ]
        )
      ),
      EnemyDefinition.new(
        "BGBlueSlaver_W2d",
        10,
        EnemyPattern.new(
          die_moves: [
            move([hit([2]), weak(1)], faces: [1, 2]),
            move([hit([3])], faces: [3, 4]),
            move([hit([2]), status(Dazed.base(), 1, :draw_top, :row)], faces: [5, 6])
          ]
        )
      ),
      EnemyDefinition.new(
        "BGBlueSlaver_W3D",
        10,
        EnemyPattern.new(
          die_moves: [
            move([hit([2]), weak(1)], faces: [1, 2]),
            move([hit([3])], faces: [3, 4]),
            move([hit([2]), status(Dazed.base(), 1, :draw_top, :row)], faces: [5, 6])
          ]
        )
      ),
      EnemyDefinition.new(
        "BGGremlinFat",
        3,
        EnemyPattern.new(script: [move([hit([1], :party)])], loop_start: 0)
      ),
      EnemyDefinition.new(
        "BGGremlinWizard",
        4,
        EnemyPattern.new(script: [move([]), move([hit([3], :party)])])
      ),
      EnemyDefinition.new(
        "BGJawWorm",
        8,
        EnemyPattern.new(
          die_moves: [
            move([strength(1), block(2)], faces: [1, 2]),
            move([hit([2]), block(1)], faces: [3, 4]),
            move([hit([3])], faces: [5, 6])
          ]
        )
      ),
      EnemyDefinition.new(
        "BGJawWorm_d1",
        10,
        EnemyPattern.new(
          die_moves: [
            move([hit([3]), block(1)], faces: [1, 2]),
            move([hit([4])], faces: [3, 4]),
            move([strength(1), block(2)], faces: [5, 6])
          ]
        )
      ),
      EnemyDefinition.new(
        "BGJawWorm_d3",
        7,
        EnemyPattern.new(
          die_moves: [
            move([hit([2]), block(1)], faces: [1, 2]),
            move([strength(1), block(2)], faces: [3, 4]),
            move([hit([3])], faces: [5, 6])
          ]
        )
      ),
      EnemyDefinition.new(
        "BGJawWorm_d2_SDA",
        10,
        EnemyPattern.new(
          die_moves: [
            move([strength(1), block(3)], faces: [1, 2]),
            move([hit([3]), block(1)], faces: [3, 4]),
            move([hit([4])], faces: [5, 6])
          ]
        )
      ),
      EnemyDefinition.new(
        "BGJawWorm_d2_DAS",
        10,
        EnemyPattern.new(
          die_moves: [
            move([hit([3]), block(1)], faces: [1, 2]),
            move([hit([4])], faces: [3, 4]),
            move([strength(1), block(3)], faces: [5, 6])
          ]
        )
      ),
      EnemyDefinition.new(
        "BGJawWorm_d2_ASD",
        10,
        EnemyPattern.new(
          die_moves: [
            move([hit([4])], faces: [1, 2]),
            move([strength(1), block(3)], faces: [3, 4]),
            move([hit([3]), block(1)], faces: [5, 6])
          ]
        )
      ),
      EnemyDefinition.new(
        "BGLagavulin",
        22,
        EnemyPattern.new(
          script: [
            move([], sleep_until: woke_up()),
            move([hit([4], :party)]),
            move([hit([4], :party)]),
            move([weak(2, :party), strength(1)])
          ],
          loop_start: 1
        )
      ),
      EnemyDefinition.new(
        "BGLagavulin_a1",
        22,
        EnemyPattern.new(
          script: [
            move([weak(2, :party)]),
            move([hit([4], :party)]),
            move([hit([4], :party), strength(1)])
          ],
          loop_start: 0
        )
      ),
      EnemyDefinition.new(
        "BGLagavulin_a12",
        24,
        EnemyPattern.new(
          script: [
            move([weak(2, :party)]),
            move([hit([4], :party), strength(1)]),
            move([hit([4], :party)])
          ],
          loop_start: 0
        )
      ),
      EnemyDefinition.new(
        "BGSentry_3D",
        8,
        EnemyPattern.new(
          die_moves: [
            move([hit([3])], faces: [1, 2, 3]),
            move([status(Dazed.base(), 1, :draw_top, :row)], faces: [4, 5, 6])
          ]
        )
      ),
      EnemyDefinition.new(
        "BGSentry_D3",
        7,
        EnemyPattern.new(
          die_moves: [
            move([status(Dazed.base(), 1, :draw_top, :row)], faces: [1, 2, 3]),
            move([hit([3])], faces: [4, 5, 6])
          ]
        )
      ),
      EnemyDefinition.new(
        "BGSentry_2D",
        7,
        EnemyPattern.new(
          die_moves: [
            move([hit([2])], faces: [1, 2, 3]),
            move([status(Dazed.base(), 1, :draw_top, :row)], faces: [4, 5, 6])
          ]
        )
      ),
      EnemyDefinition.new(
        "BGSentry_2D_a1",
        8,
        EnemyPattern.new(
          script: [
            move([status(Dazed.base(), 1, :draw_top, :row)]),
            move([hit([2])]),
            move([status(Dazed.base(), 2, :draw_top, :row)])
          ],
          loop_start: 1
        )
      ),
      EnemyDefinition.new(
        "BGSentry_2D_a12",
        9,
        EnemyPattern.new(
          script: [
            move([status(Dazed.base(), 1, :draw_top, :party)]),
            move([hit([2])]),
            move([status(Dazed.base(), 2, :draw_top, :row)])
          ],
          loop_start: 1
        )
      ),
      EnemyDefinition.new("BGGremlinSneaky", 2, hit([2])),
      EnemyDefinition.new("BGSpikeSlime_S", 3, hit([1])),
      EnemyDefinition.new(
        "BGSpikeSlime_M_2DV",
        5,
        EnemyPattern.new(
          die_moves: [
            move([hit([2])], faces: [1, 2]),
            move([hit([1]), status(Dazed.base(), 1, :draw_top, :row)], faces: [3, 4]),
            move([hit([1]), vulnerable(1)], faces: [5, 6], acts_last: true)
          ]
        )
      ),
      EnemyDefinition.new(
        "BGSpikeSlime_M_V2D",
        5,
        EnemyPattern.new(
          die_moves: [
            move([hit([1]), vulnerable(1)], faces: [1, 2], acts_last: true),
            move([hit([2])], faces: [3, 4]),
            move([hit([1]), status(Dazed.base(), 1, :draw_top, :row)], faces: [5, 6])
          ]
        )
      ),
      EnemyDefinition.new(
        "BGSpikeSlime_M_DV2",
        5,
        EnemyPattern.new(
          die_moves: [
            move([hit([1]), status(Dazed.base(), 1, :draw_top, :row)], faces: [1, 2]),
            move([hit([1]), vulnerable(1)], faces: [3, 4], acts_last: true),
            move([hit([2])], faces: [5, 6])
          ]
        )
      ),
      EnemyDefinition.new(
        "BGSpikeSlime_M_VD2",
        5,
        EnemyPattern.new(
          die_moves: [
            move([hit([1]), vulnerable(1)], faces: [1, 2], acts_last: true),
            move([hit([1]), status(Dazed.base(), 1, :draw_top, :row)], faces: [3, 4]),
            move([hit([2])], faces: [5, 6])
          ]
        )
      ),
      EnemyDefinition.new(
        "BGRedSlaver",
        10,
        EnemyPattern.new(
          die_moves: [
            move([hit([2]), status(Dazed.base(), 1, :draw_top, :row)], faces: [1, 2]),
            move([hit([2]), vulnerable(1)], faces: [3, 4], acts_last: true),
            move([hit([3])], faces: [5, 6])
          ]
        )
      ),
      EnemyDefinition.new(
        "BGHexaghost",
        36,
        EnemyPattern.new(
          script: [
            move([hit([1], :party), status(Burn.base(), 1, :discard, :party)]),
            move([hit([2, 2], :party), status(Burn.base(), 1, :discard, :party)]),
            move([status(Burn.base(), 2, :discard, :party)]),
            move([block(5), hit([3], :party)]),
            move([hit([2], :party), status(Burn.base(), 1, :discard, :party)]),
            move([hit([3, 3], :party), status(Burn.base(), 2, :discard, :party), strength(1)])
          ],
          loop_start: 0
        )
      ),
      EnemyDefinition.new(
        "BGHexaghost_a10",
        38,
        EnemyPattern.new(
          script: [
            move([hit([1], :party), status(Burn.base(), 2, :discard, :party)]),
            move([hit([2, 2], :party), status(Burn.base(), 1, :discard, :party)]),
            move([status(Burn.base(), 2, :discard, :party)]),
            move([block(5), hit([4], :party)]),
            move([hit([3], :party), status(Burn.base(), 1, :discard, :party)]),
            move([hit([3, 3], :party), status(Burn.base(), 2, :discard, :party), strength(1)])
          ],
          loop_start: 0
        )
      )
    ]
  end

  defp woke_up do
    damage = Quantity.combat_stat(Target.relative(:self), :hp_lost)
    Condition.compare(:gt, damage, Quantity.literal(:hp, 0))
  end
end
