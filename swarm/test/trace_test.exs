defmodule SpireSwarm.TraceTest do
  use ExUnit.Case, async: true

  alias Spire.Content.BoardGame.Potions
  alias SpireML.Strategic.Runner
  alias SpireML.Tactical.{Position, Search}
  alias SpireSwarm.{CampaignSelfPlay, Experience, Rollout, Tactical, Trace, Worker}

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
end
