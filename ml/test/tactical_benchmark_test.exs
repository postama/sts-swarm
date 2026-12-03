defmodule SpireML.TacticalBenchmarkTest do
  use ExUnit.Case, async: true

  alias SpireML.Tactical.{Baseline, Benchmark, Position}

  test "each tactical objective is attainable and passing the turn misses it" do
    for suite <- [:lethal, :tradeoff], test_case <- Benchmark.cases(suite, 1..2) do
      fail = Benchmark.play(test_case, fn _, rng -> {:end_turn, rng} end, 1)
      refute fail.success

      solution =
        case {suite, test_case.variant} do
          {:lethal, 0} -> ["BGStrike_R", "BGStrike_R", "BGStrike_R"]
          {:lethal, 1} -> ["BGBash", "BGStrike_R"]
          {:tradeoff, 0} -> ["BGStrike_R+", "BGDefend_R+"]
          {:tradeoff, 1} -> ["BGStrike_R+", "BGStrike_R"]
        end

      policy = fn combat, remaining ->
        case remaining do
          [card | tail] ->
            action =
              Enum.find(Position.observe(combat).actions, fn
                {:play, action} -> combat.catalog.copies[action.copy] == card
                _ -> false
              end)

            assert action
            {action, tail}

          [] ->
            actions = Position.observe(combat).actions
            {Enum.find(actions, hd(actions), &(&1 == :end_turn)), []}
        end
      end

      assert Benchmark.play(%{test_case | rng: solution}, policy, 8).success
    end
  end

  test "baseline evaluation is paired and deterministic on all three suites" do
    cases = Enum.flat_map(Benchmark.suites(), &Benchmark.cases(&1, 1..2))

    for policy <- [&Baseline.random/2, &Baseline.greedy/2] do
      result = Benchmark.evaluate(cases, fn _ -> policy end, 100)
      assert result == Benchmark.evaluate(cases, fn _ -> policy end, 100)
      assert result.lethal.cases == 4
      assert result.tradeoff.cases == 4
      assert result.tradeoff.variants[0].cases == 2
      assert result.tradeoff.variants[1].cases == 2
      assert result.act_one.cases == 8
    end
  end

  test "expanded Act I includes elites with the drafted deck" do
    cases = Benchmark.cases(:act_one, 1..1, :expanded)
    assert length(cases) == 7

    sentries = Enum.find(cases, &(&1.variant == "BoardGame:3 Sentries"))
    assert length(sentries.combat.enemy_order) == 3
    assert "BGUppercut+" in Map.values(sentries.combat.catalog.copies)

    result = Benchmark.evaluate(cases, fn _ -> &Baseline.greedy/2 end, 120)
    assert result.act_one.cases == 7
    assert result.act_one.truncated == 0
  end

  test "pass previews follow the visible discard sequence through Block and selected intent" do
    [attack, idle] = Benchmark.cases(:tradeoff, 1..1)
    assert Position.pass_loss(attack.combat) == 1
    assert Position.pass_loss(idle.combat) == 0

    defend =
      Enum.find(Position.observe(attack.combat).actions, fn
        {:play, action} -> attack.combat.catalog.copies[action.copy] == "BGDefend_R+"
        _ -> false
      end)

    assert attack.combat |> Position.step(defend) |> Position.pass_loss() == 0
  end
end
