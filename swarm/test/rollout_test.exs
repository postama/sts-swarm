defmodule SpireSwarm.RolloutTest do
  use ExUnit.Case, async: true

  alias SpireSwarm.{Benchmark, Rollout}

  test "both workloads produce repeatable, seed-specific digests and terminal counts" do
    for kind <- [:combat, :run] do
      result = Rollout.run_chunk(kind, 101, 8)
      assert result == Rollout.run_chunk(kind, 101, 8)
      refute result.digest == Rollout.run_chunk(kind, 102, 8).digest
      assert result.count == 8
      assert result.wins + result.losses == 8
      assert result.decisions > 0
      assert result.digest =~ ~r/^[0-9a-f]{64}$/
    end
  end

  test "campaign benchmark seeds exercise Act III" do
    assert Rollout.run_chunk(:run, 101, 32).act_iii > 0
  end

  test "native throughput uses identical chunks at each concurrency" do
    for {_kind, workload} <- Benchmark.run(4) do
      assert Enum.map(workload.native, & &1.workers) == [1, 2, 4]
      assert hd(workload.native).scaling == 1.0
      assert Enum.all?(workload.native, &(&1.sims_per_sec > 0))
      assert length(workload.chunks) == 4
    end
  end
end
