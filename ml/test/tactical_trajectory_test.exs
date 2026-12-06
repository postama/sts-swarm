defmodule SpireML.TacticalTrajectoryTest do
  use ExUnit.Case, async: true
  alias SpireML.Strategic.Policy
  alias SpireML.Tactical.{Benchmark, Position, Search, Trajectory}

  test "visit sampling skips zero weights and falls back to the last positive action" do
    actions = [:unvisited, :first, :last, :tail]
    weights = [0.0, 0.25, 0.7499999403953552, 0.0]

    assert Trajectory.sample(actions, weights, 0.0) == :first
    assert Trajectory.sample(actions, weights, 0.99999999) == :last
    assert Trajectory.sample(actions, weights, 1.0) == :last
  end

  test "late combat uses noisy search and samples the visits" do
    [game | _] = Benchmark.cases(:lethal, 3..3)
    combat = %{game.combat | turn: 10}
    frame = Position.frame(combat)
    search = [simulations: 16, depth: 1]

    guide = fn frame ->
      %{
        policy: List.duplicate(1 / length(frame.actions), length(frame.actions)),
        value: [0.5, 0.5]
      }
    end

    {rng, selected} =
      Enum.find_value(1..32, fn seed ->
        rng = Spire.RNG.new(seed)

        {result, next_rng} =
          Search.run(combat, game.deck, rng, guide, [root_noise: true] ++ search)

        {index, _} = Policy.sample(result.policy, next_rng)

        if Enum.fetch!(frame.actions, index) != result.action and
             not Position.terminal?(Position.step(combat, Enum.fetch!(frame.actions, index))),
           do: {rng, index}
      end)

    assert {:truncated, [^selected], _} =
             Trajectory.collect(%{game | combat: combat, rng: rng}, guide, search, 1)
  end

  test "self-play replays public frames, visit targets, and one terminal value" do
    [test_case | _] = Benchmark.cases(:lethal, 3..3)
    search = [simulations: 16, depth: 12]

    guide = fn frame ->
      %{
        policy: List.duplicate(1 / length(frame.actions), length(frame.actions)),
        value: [0.5, 0.5]
      }
    end

    assert {:ok, rows, outcome} = result = Trajectory.collect(test_case, guide, search, 80)
    assert result == Trajectory.collect(test_case, guide, search, 80)
    assert {:truncated, [], _} = Trajectory.collect(test_case, guide, search, 0)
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
