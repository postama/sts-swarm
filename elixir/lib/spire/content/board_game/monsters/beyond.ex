defmodule Spire.Content.BoardGame.Monsters.Beyond do
  @moduledoc false
  alias Spire.{EnemyDefinition, EnemyPattern}
  import Spire.Content.BoardGame.Monsters.Actions
  alias Spire.Content.BoardGame.Cards.{Dazed, Slimed, VoidCard}

  def definitions do
    [
      EnemyDefinition.new(
        "BGAwakenedOne2",
        50,
        EnemyPattern.new(
          script: [
            move([hit([7], :party)]),
            move([hit([4], :party), status(VoidCard.base(), 2, :discard, :party)]),
            move([hit([3, 3], :party), strength(1)])
          ],
          loop_start: 0
        )
      ),
      EnemyDefinition.new(
        "BGDeca",
        50,
        EnemyPattern.new(
          script: [
            move([hit([3, 3], :party)]),
            move([
              status(Dazed.base(), 1, :draw_top, :party),
              status(Slimed.base(), 1, :discard, :party)
            ])
          ],
          loop_start: 0
        )
      ),
      EnemyDefinition.new(
        "BGDeca_a10",
        55,
        EnemyPattern.new(
          script: [
            move([hit([3, 3], :party)]),
            move([
              status(Dazed.base(), 1, :draw_top, :party),
              status(Slimed.base(), 2, :discard, :party)
            ])
          ],
          loop_start: 0
        )
      ),
      EnemyDefinition.new(
        "BGDonu",
        50,
        EnemyPattern.new(
          script: [move([strength(1, :all_enemies)]), move([hit([3, 3], :party)])],
          loop_start: 0
        )
      ),
      EnemyDefinition.new(
        "BGDonu_a10",
        55,
        EnemyPattern.new(
          script: [move([strength(1, :all_enemies)]), move([hit([3, 3], :party)])],
          loop_start: 0
        )
      ),
      EnemyDefinition.new(
        "BGMaw",
        28,
        EnemyPattern.new(
          script: [
            move([vulnerable(1, :party)], acts_last: true),
            move([hit([2, 2])]),
            move([strength(2)]),
            move([hit([6])])
          ],
          loop_start: 1
        )
      ),
      EnemyDefinition.new(
        "BGMaw_a7",
        28,
        EnemyPattern.new(
          script: [
            move([hit([2], :party), vulnerable(1, :party)], acts_last: true),
            move([hit([2, 2])]),
            move([strength(2)]),
            move([hit([8])])
          ],
          loop_start: 1
        )
      ),
      EnemyDefinition.new(
        "BGRepulsor_3D",
        7,
        EnemyPattern.new(
          die_moves: [
            move([hit([3])], faces: [1, 2, 3]),
            move([hit([1]), status(Dazed.base(), 2, :draw_top, :row)], faces: [4, 5, 6])
          ]
        )
      ),
      EnemyDefinition.new(
        "BGRepulsor_D3",
        7,
        EnemyPattern.new(
          die_moves: [
            move([hit([1]), status(Dazed.base(), 2, :draw_top, :row)], faces: [1, 2, 3]),
            move([hit([3])], faces: [4, 5, 6])
          ]
        )
      )
    ]
  end
end
