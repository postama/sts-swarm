defmodule SpireSwarm.TraceTest do
  use ExUnit.Case, async: true

  alias SpireSwarm.{Rollout, Tactical, Trace}

  test "combat trace has the exact terminal record and ordered actions" do
    for seed <- 101..104 do
      {record, trace} = Rollout.replay(:combat, seed, Trace)
      assert [^record] = Rollout.outcomes(:combat, seed, 1)
      assert_terminal(trace.summary, record)
      assert length(trace.summary.final_deck) == 10
      assert Enum.any?(trace.summary.relics, &(&1.name == "Burning Blood"))
      assert hd(trace.combat.turns).number == 1
      assert Enum.all?(trace.combat.turns, &(&1.die in 1..6))

      assert Enum.any?(trace.combat.turns, fn turn ->
               turn.hand != [] and Enum.any?(turn.actions, &(&1.kind == :play))
             end)

      assert Enum.any?(trace.combat.turns, &(&1.enemy_before && &1.enemy_after))
      assert Trace.run(:combat, seed) == trace
    end

    first = Trace.run(:combat, 101).combat.turns |> hd()
    assert hd(first.enemies).name == "Jaw Worm"

    assert Enum.map(first.actions, & &1.label) ==
             List.duplicate("Play Strike → Jaw Worm", 3) ++
               ["End Turn", "Discard Defend", "Discard Defend"]

    assert %{hp: 10, block: 0} == first.enemy_before
    assert %{hp: 8, block: 0} == first.enemy_after
  end

  test "campaign traces preserve the chunk digest and capture floor and reward decisions" do
    start = 101
    chunk = Rollout.run_chunk(:run, start, 3)
    digest = chunk.digest
    traces = Enum.map(start..(start + 2), &Trace.run(:run, &1))
    assert Enum.any?(traces, &(&1.summary.acts_reached > 1))

    assert chunk.total_floors ==
             Enum.sum(for trace <- traces, do: Enum.count(trace.floors, &(&1.floor > 0)))

    for {seed, _} = record <- Rollout.outcomes(:run, start, 3) do
      trace = Trace.verified(:run, seed, start, 3, digest)
      assert trace.verification == :chunk_digest
      assert_terminal(trace.summary, record)
      assert [%{kind: :neow, floor: 0, decisions: opening} | _] = trace.floors
      assert Enum.any?(opening, &(&1.kind == :neow))

      assert Enum.any?(trace.floors, fn
               %{combat: %{turns: [first | _]}} -> first.enemies != [] and first.actions != []
               _ -> false
             end)

      assert Enum.any?(trace.floors, fn floor ->
               Enum.any?(floor.decisions, fn
                 %{kind: :reward, action: :claim, offered: [_ | _], selected: [_]} -> true
                 _ -> false
               end)
             end)

      assert Enum.all?(trace.floors, &is_integer(&1.before.gold))

      assert trace.summary.floors_cleared ==
               Enum.count(trace.floors, &(&1.floor > 0 and &1.cleared))
    end

    assert %{error: "Replay did not match the reported chunk digest."} =
             Trace.verified(:run, start, start, 3, String.duplicate("0", 64))

    assert %{error: "Seed is outside this chunk."} = Trace.verified(:run, 100, start, 3, digest)
  end

  test "Tactical inspector verifies the sampled episode and reports an experience mismatch" do
    guide = fn frame ->
      %{
        policy: List.duplicate(1 / length(frame.actions), length(frame.actions)),
        value: [0.5, 0.5]
      }
    end

    options = [simulations: 4, limit: 120, depth: 4, exploration: 1.2]
    seed = 101

    assert [^seed, hp, decisions, value, [_ | _]] =
             episode = Tactical.experience(seed, guide, options)

    trace = Trace.tactical(seed, guide, options, episode)
    assert trace.verification == :experience_record
    assert trace.summary.hp == hp
    assert trace.summary.decisions == decisions
    assert trace.summary.outcome == if(hd(value) == 1, do: :won, else: :lost)
    assert Enum.sum(Enum.map(trace.combat.turns, &length(&1.actions))) == decisions
    assert %{error: _} = Trace.tactical(seed, guide, options, List.replace_at(episode, 1, hp + 1))
  end

  defp assert_terminal(summary, {seed, {status, hp, decisions, act, _}}) do
    assert summary.seed == seed
    assert summary.outcome == %{wins: :won, losses: :lost, truncated: :capped}[status]
    assert summary.hp == hp
    assert summary.decisions == decisions
    assert summary.acts_reached == act
  end
end
