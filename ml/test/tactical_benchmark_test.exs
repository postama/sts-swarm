defmodule SpireML.TacticalBenchmarkTest do
  use ExUnit.Case, async: true

  alias SpireML.Tactical.Benchmark

  test "baseline evaluation is paired and deterministic on all three suites" do
    for policy <- ["random", "greedy"] do
      result = Benchmark.evaluate(Benchmark.suites(), [1, 2], policy, nil, "{}", 100)
      assert result == Benchmark.evaluate(Benchmark.suites(), [1, 2], policy, nil, "{}", 100)
      assert result.lethal.cases == 4
      assert result.tradeoff.cases == 4
      assert result.tradeoff.variants[0].cases == 2
      assert result.tradeoff.variants[1].cases == 2
      assert result.act_one.cases == 56
    end
  end

  test "multi-character Act I pairs the four physical starters and three drafted elites" do
    result = Benchmark.evaluate([:act_one], [101, 104], "greedy", nil, "{}", 120, 4).act_one
    assert result.cases == 112

    loadouts = [ironclad: 10, silent: 9, defect: 9, watcher: 9]

    for {character, max_hp} <- loadouts do
      summary = result.characters[character]
      assert summary.cases == 28
      assert summary.win_rate == summary.wins / 28
      assert_in_delta summary.mean_hp_fraction, summary.mean_hp / max_hp, 1.0e-10
    end

    assert result.wins == Enum.sum(for {_, summary} <- result.characters, do: summary.wins)

    assert_in_delta result.mean_hp_fraction,
                    Enum.sum(for {_, summary} <- result.characters, do: summary.mean_hp_fraction) /
                      4,
                    1.0e-10
  end
end
