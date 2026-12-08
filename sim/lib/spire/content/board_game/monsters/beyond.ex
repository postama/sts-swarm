defmodule Spire.Content.BoardGame.Monsters.Beyond do
  @moduledoc false
  alias Spire.{EnemyDefinition, EnemyPattern, PowerChange, Quantity, Target}
  import Spire.Content.BoardGame.Monsters.Actions
  alias Spire.Content.BoardGame.Cards.{Dazed, Slimed}
  alias Spire.Content.BoardGame.Powers.SpikerThorns

  def definitions do
    [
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
    ] ++ spikers()
  end

  defp spikers do
    thorns =
      PowerChange.new(
        :apply_power,
        Target.relative(:self),
        SpikerThorns.definition(),
        Quantity.literal(:count, 1)
      )

    actions = %{?2 => [hit([2])], ?T => [thorns]}

    for pattern <- ["2T", "T2"] do
      rules = EnemyPattern.new(setup: thorns, die_moves: die_moves(pattern, actions))
      EnemyDefinition.new("BGSpiker_" <> pattern, 10, rules)
    end
  end
end
