defmodule SpireML.TacticalTrajectoryTest do
  use ExUnit.Case, async: true
  alias SpireML.Tactical.{Benchmark, Trajectory}

  test "self-play replays public frames, visit targets, and one terminal value" do
    [test_case | _] = Benchmark.cases(:lethal, 3..3)
    search = [simulations: 16, depth: 12]

    assert {:ok, rows, outcome} = result = Trajectory.collect(test_case, :uniform, search, 80)
    assert result == Trajectory.collect(test_case, :uniform, search, 80)
    assert {:truncated, [], _} = Trajectory.collect(test_case, :uniform, search, 0)
    assert length(rows) > 1

    for row <- rows do
      assert row.value == [if(outcome.won, do: 1.0, else: 0.0), outcome.hp_fraction]
      assert length(row.policy) == length(row.frame.actions)
      assert_in_delta Enum.sum(row.policy), 1.0, 1.0e-7
      refute Map.has_key?(row.frame.observation.state, :rng)
      refute Map.has_key?(row.frame.observation.state.zones["player"], :draw)
    end
  end
end
