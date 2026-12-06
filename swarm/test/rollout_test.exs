defmodule SpireSwarm.RolloutTest do
  use ExUnit.Case, async: true

  alias SpireSwarm.Rollout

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
end
