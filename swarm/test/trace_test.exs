defmodule SpireSwarm.TraceTest do
  use ExUnit.Case, async: true

  alias Spire.Content.BoardGame.Potions
  alias SpireML.Strategic.Runner
  alias SpireML.Tactical.{Position, Search}
  alias SpireSwarm.{CampaignSelfPlay, Experience, Rollout, Tactical, Trace, Worker}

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

  test "Ascension 13 heuristic campaigns replay the matching chunk" do
    seed = 101
    high = Rollout.run_chunk(:run, seed, 2, 13)
    assert high == Rollout.run_chunk(:run, seed, 2, 13)
    refute high.digest == Rollout.run_chunk(:run, seed, 2, 0).digest
    assert %{verification: :chunk_digest} = Trace.verified(:run, seed, seed, 2, high.digest, 13)
    assert %{error: _} = Trace.verified(:run, seed, seed, 2, high.digest)
  end

  test "Tactical evaluation records noiseless search and always selects a highest-visit action" do
    seed = 101
    options = [simulations: 8, limit: 120, depth: 4, ascension: 13, evaluation: true]

    guide = fn frame ->
      %{
        policy: List.duplicate(1 / length(frame.actions), length(frame.actions)),
        value: [0.5, 0.5]
      }
    end

    %{combat: combat, deck: deck, rng: rng, encounter: encounter} =
      Rollout.tactical_case(seed, 13)

    assert encounter.ascension == 13
    assert Rollout.tactical_case(seed, 0).encounter.ascension == 0

    assert [^seed, hp, decisions, value, [_, frames]] =
             episode = Tactical.experience(seed, guide, options)

    assert episode == Tactical.experience(seed, guide, options)
    refute episode == Tactical.experience(seed, guide, Keyword.put(options, :evaluation, false))

    root = Position.frame(combat)

    {root_search, _} =
      Search.run(
        combat,
        deck,
        rng,
        guide,
        Keyword.merge(options, root_frame: root, root_noise: false)
      )

    assert [[_, policy, selected] | _] = frames
    assert policy == root_search.policy
    assert Enum.at(root.actions, selected) == root_search.action

    assert Enum.all?(frames, fn [_, policy, index] ->
             Enum.at(policy, index) == Enum.max(policy)
           end)

    trace = Trace.tactical(seed, guide, options, episode)
    assert trace.verification == :experience_record
    selected = Enum.map(frames, &List.last/1)
    expected = %{hp: hp, decisions: decisions, value: value}

    assert Trace.tactical_playback(seed, selected, expected, 13) == %{
             trace
             | verification: :recorded_actions
           }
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

    [^seed, ^hp, ^decisions, ^value, [_, frames]] = episode
    selected = Enum.map(frames, fn [_, _, index] -> index end)
    expected = %{hp: hp, decisions: decisions, value: value}

    assert Trace.tactical_playback(seed, selected, expected) ==
             %{trace | verification: :recorded_actions}

    assert {:reply, json, nil} =
             Worker.handle_call(
               ["playback", "tactical_self_play", seed, JSON.encode!([selected, expected]), 0],
               self(),
               nil
             )

    assert JSON.decode!(json)["verification"] == "recorded_actions"

    for invalid <- [tl(selected), selected ++ [0], [-1 | tl(selected)], [999 | tl(selected)]] do
      assert %{error: _} = Trace.tactical_playback(seed, invalid, expected)
    end

    assert %{error: _} = Trace.tactical_playback(seed, selected, %{expected | hp: hp + 1})
  end

  test "campaign playback matches the model trace and rejects mismatched choices and summary" do
    seed = 101

    strategic_guide = fn frame ->
      %{policy: List.duplicate(1 / length(frame.actions), length(frame.actions))}
    end

    tactical_guide = fn frame ->
      %{
        policy: List.duplicate(1 / length(frame.actions), length(frame.actions)),
        value: [0.5, 0.5]
      }
    end

    options = [simulations: 2, exploration: 1.2]

    {_, [^seed, summary, strategic, combats, _, analytics] = episode} =
      CampaignSelfPlay.play(seed, strategic_guide, tactical_guide, options)

    assert analytics.character == "silent"
    assert summary.losses + summary.wins == 1
    assert summary.combats > 0

    strategic = Enum.map(strategic, &Enum.at(&1, 1))
    selected = Enum.map(combats, fn combat -> Enum.map(combat.frames, &List.last/1) end)
    digest = Experience.digest(CampaignSelfPlay.encode_episode(episode))
    trace = Trace.campaign(seed, strategic_guide, tactical_guide, options, digest)
    assert trace.verification == :experience_record

    assert Trace.campaign_playback(seed, strategic, selected, summary) ==
             %{trace | verification: :recorded_actions}

    assert {:reply, json, nil} =
             Worker.handle_call(
               [
                 "playback",
                 "campaign_self_play",
                 seed,
                 JSON.encode!([strategic, selected, summary]),
                 0,
                 "all"
               ],
               self(),
               nil
             )

    assert JSON.decode!(json)["verification"] == "recorded_actions"

    [first | rest] = selected

    for invalid <- [rest, selected ++ [[]], [[999 | tl(first)] | rest], [first ++ [0] | rest]] do
      assert %{error: _} = Trace.campaign_playback(seed, strategic, invalid, summary)
    end

    assert %{error: _} = Trace.campaign_playback(seed, [nil | tl(strategic)], selected, summary)
    assert %{error: _} = Trace.campaign_playback(seed, strategic ++ [0], selected, summary)

    assert %{error: _} =
             Trace.campaign_playback(seed, strategic, selected, %{summary | hp: summary.hp + 1})

    legacy =
      List.update_at(episode, 3, fn combats ->
        Enum.map(
          combats,
          &Map.update!(&1, :frames, fn frames ->
            Enum.map(frames, fn [frame, policy, _] -> [frame, policy] end)
          end)
        )
      end)

    size = fn record -> byte_size(:zlib.gzip(CampaignSelfPlay.encode_episode(record))) end
    assert size.(episode) < size.(legacy) * 1.02
  end

  test "capped campaign keeps the choices for its unfinished combat" do
    {run, rng} = Rollout.campaign_case(101)
    limit = 12
    options = [observer: Trace, combat_limit: 150]
    search = [simulations: 2, depth: 2, exploration: 1.2, potion_pool: Potions.shuffled_deck(0)]

    guide = fn frame ->
      %{
        policy: List.duplicate(1 / length(frame.actions), length(frame.actions)),
        value: [0.5, 0.5]
      }
    end

    played = Runner.play(run, rng, :random, guide, search, limit, options)

    assert played.status == :decision_limit
    assert [_ | _] = played.capped_strategic
    assert [_ | _] = played.pending_combat

    assert {:ok, replayed} =
             Runner.replay_actions(
               run,
               played.capped_strategic,
               [played.pending_combat],
               limit,
               options
             )

    assert replayed.status == played.status
    assert replayed.final_run == played.final_run
    assert replayed.capture == played.capture
  end

  defp assert_terminal(summary, {seed, {status, hp, decisions, act, _}}) do
    assert summary.seed == seed
    assert summary.outcome == %{wins: :won, losses: :lost, truncated: :capped}[status]
    assert summary.hp == hp
    assert summary.decisions == decisions
    assert summary.acts_reached == act
  end
end
