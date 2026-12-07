defmodule SpireSwarm.CampaignSelfPlayTest do
  use ExUnit.Case, async: true

  alias Spire.{Catalog, Codec, ModelObservation, Run, State}
  alias SpireML.Strategic.Runner
  alias SpireSwarm.{CampaignSelfPlay, Experience, Rollout, Tensor, Trace}
  alias SpireTactical.Features

  @fixture Path.join(__DIR__, "fixtures/strategic_exla/parity.json.gz")

  test "episode JSON orders a large analytics map by JSON key and preserves raw frames" do
    pairs = Enum.map(1..40, &{"card-#{&1}", [0, 1, 2]})
    cards = Map.new(pairs)
    sorted = pairs |> Enum.sort() |> Enum.map_join(",", fn {key, _} -> ~s("#{key}":[0,1,2]) end)
    raw_frame = ~s({"z":1,"a":2})
    episode = [%{10 => true, 2 => false, :cards => cards}, {:json_frame, raw_frame}]
    expected = ~s([{"10":true,"2":false,"cards":{#{sorted}}},#{raw_frame}])

    encoded = CampaignSelfPlay.encode_episode(episode)
    assert encoded == expected
    assert Experience.digest(encoded) == Experience.digest(expected)
  end

  test "a campaign truncated in combat reports live player HP" do
    {run, _rng} = Rollout.campaign_case(101, 0, "ironclad")

    run =
      run
      |> Stream.iterate(fn run -> Run.step(run, hd(Run.legal_actions(run))) end)
      |> Stream.take(20)
      |> Enum.find(&(&1.phase == :combat))

    combat = run.combat
    actor = State.actor!(combat.state, combat.player)
    combat = %{combat | state: State.put_actor(combat.state, combat.player, %{actor | hp: 2})}
    run = %{run | combat: combat}

    result = %{
      final_run: run,
      status: :combat_limit,
      won: false,
      combats: [],
      steps: 10,
      floors: 0,
      decision_mix: %{}
    }

    assert %{hp: 2, truncated: 1, combats: 0} = CampaignSelfPlay.summary(result)
  end

  test "matches six compact CPU EXLA frames spanning the three printed acts" do
    fixture = @fixture |> File.read!() |> :zlib.gunzip() |> JSON.decode!()

    schema =
      Tensor.schema!(%{
        "version" => Features.version(),
        "scales" => Map.new(Features.scales(), fn {key, scale} -> {to_string(key), scale} end),
        "vocabulary" => fixture["vocabulary"]
      })

    for reference <- fixture["frames"] do
      run = Codec.decode_run(reference["run"])
      frame = Runner.frame(run)

      assert to_string(run.region) == reference["act"]

      assert Enum.map(frame.actions, &inspect(ModelObservation.engine_action(run, &1))) ==
               reference["actions"]

      prepared = CampaignSelfPlay.prepare(frame)
      assert Experience.encode_frame(prepared) == reference["compact"], reference["kind"]

      assert <<"STI2", 1::little-32, entities::little-32, actions::little-32, 1::little-32,
               _::binary>> = Tensor.pack([prepared], schema)

      assert entities == length(prepared.entities)
      assert actions == length(prepared.actions)
    end
  end

  test "campaign character is deterministic from the manifest and seed through both replay modes" do
    guide = fn frame ->
      %{
        policy: List.duplicate(1 / length(frame.actions), length(frame.actions)),
        value: [0.5, 0.5]
      }
    end

    options = [simulations: 1, exploration: 1.4, evaluation: true]

    for {character, seed} <- Enum.with_index(~w(ironclad silent defect watcher), 100) do
      {run, _rng} = fixed = Rollout.campaign_case(seed, 0, character)
      assert fixed == Rollout.campaign_case(seed, 0, "all")
      assert elem(Rollout.campaign_case(seed + 4, 0, "all"), 0).character == run.character
      assert Atom.to_string(run.character) == character

      starter = SpireML.Character.combat_starter(character)
      assert State.actor!(run.items.state, run.items.owner).hp == starter["max_hp"]

      assert Enum.map(run.items.deck, &Catalog.card!(run.items.catalog, run.items.state, &1).key) ==
               starter["cards"]

      assert run.items.order == starter["relics"]

      for {selection, seed} <- [{character, seed + 1}, {"all", seed}] do
        options = Keyword.put(options, :character, selection)

        {result, [^seed, summary, strategic, combats, _, analytics] = episode} =
          CampaignSelfPlay.play(seed, guide, guide, options)

        assert result.final_run.character == run.character
        assert analytics.character == character
        digest = Experience.digest(CampaignSelfPlay.encode_episode(episode))
        trace = Trace.campaign(seed, guide, guide, options, digest)
        assert trace.verification == :experience_record

        strategic =
          if summary.truncated == 1, do: strategic, else: Enum.map(strategic, &Enum.at(&1, 1))

        selected =
          Enum.map(combats, fn
            %{selected: selected} -> selected
            %{frames: frames} -> Enum.map(frames, &List.last/1)
          end)

        assert Trace.campaign_playback(seed, strategic, selected, summary, 0, selection) ==
                 %{trace | verification: :recorded_actions}
      end
    end
  end

  test "campaign evaluation uses the Ascension run rules and greedy decisions" do
    seed = 101
    {base, _} = Rollout.campaign_case(seed, 0, "ironclad")
    {high, _} = Rollout.campaign_case(seed, 13, "ironclad")
    assert base.ascension == 0
    assert high.ascension == 13
    assert State.actor!(base.items.state, base.items.owner).hp == 10
    assert State.actor!(high.items.state, high.items.owner).hp == 8

    guide = fn frame ->
      %{
        policy: List.duplicate(1 / length(frame.actions), length(frame.actions)),
        value: [0.5, 0.5]
      }
    end

    strategic_guide = fn frame ->
      %{policy: [0.75 | List.duplicate(0.25 / length(frame.actions), length(frame.actions) - 1)]}
    end

    options = [
      simulations: 4,
      exploration: 1.4,
      ascension: 13,
      evaluation: true,
      character: "ironclad"
    ]

    {_, [^seed, summary, strategic, combats, _, analytics] = episode} =
      CampaignSelfPlay.play(seed, strategic_guide, guide, options)

    assert analytics.character == "ironclad"
    assert summary.truncated == 0
    assert Enum.all?(strategic, fn [_, index | _] -> index == 0 end)
    assert Enum.any?(combats, &(&1.frames != []))

    assert Enum.all?(combats, fn combat ->
             Enum.all?(combat.frames, fn [_, policy, index] ->
               Enum.at(policy, index) == Enum.max(policy)
             end)
           end)

    digest = Experience.digest(CampaignSelfPlay.encode_episode(episode))
    trace = Trace.campaign(seed, strategic_guide, guide, options, digest)
    assert trace.verification == :experience_record
    strategic = Enum.map(strategic, &Enum.at(&1, 1))
    selected = Enum.map(combats, fn combat -> Enum.map(combat.frames, &List.last/1) end)

    assert Trace.campaign_playback(seed, strategic, selected, summary, 13, "ironclad") ==
             %{trace | verification: :recorded_actions}
  end

  @tag :tmp_dir
  test "flushed slices match uninterrupted experience and both replay modes", %{tmp_dir: tmp} do
    guide = fn frame ->
      %{
        policy: List.duplicate(1.0 / length(frame.actions), length(frame.actions)),
        value: [0.5, 0.5]
      }
    end

    strategic_guide = fn %{actions: candidates} ->
      %{policy: List.duplicate(1.0 / length(candidates), length(candidates)), value: [0.5, 0.5]}
    end

    options = [simulations: 4, exploration: 1.4]

    {result, [101, summary, strategic, tactical, dictionary, analytics] = episode} =
      CampaignSelfPlay.play(101, strategic_guide, guide, options, Trace)

    slices =
      Stream.unfold({nil, 0}, fn
        nil ->
          nil

        {checkpoint, flushed} ->
          slice =
            CampaignSelfPlay.segment(
              101,
              checkpoint,
              strategic_guide,
              guide,
              Keyword.put(options, :slice, 8),
              Trace
            )

          flushed = flushed + length(JSON.decode!(slice.tactical))
          {checkpoint, wire} = Map.pop(slice, :checkpoint)

          if checkpoint do
            {{_run, campaign, _left, _course}, lookup, totals} = checkpoint
            assert campaign.decisions == []
            assert campaign.combats == []
            assert length(campaign.capture.floors) == 1
            assert totals.combats == flushed
            assert map_size(lookup) >= length(JSON.decode!(wire.dictionary))

            restored =
              checkpoint |> :erlang.term_to_binary([:compressed]) |> :erlang.binary_to_term()

            {wire, {restored, flushed}}
          else
            {wire, nil}
          end
      end)
      |> Enum.to_list()

    assert length(slices) > 2
    assert Enum.any?(Enum.drop(slices, -1), &(&1.tactical != "[]"))
    assert Enum.count(slices, &(&1.strategic != [])) > 1
    assert Enum.count(slices, &(&1.dictionary != "[]")) > 1
    assert summary.combats > 1
    assert length(dictionary) > 1
    assert analytics == result.analytics

    input = Path.join(tmp, "slices.json")
    File.write!(input, JSON.encode!(slices))
    on_exit(fn -> File.rm!(input) end)

    {encoded, 0} =
      System.cmd("node", [
        "--input-type=module",
        "-e",
        """
        import { readFileSync } from 'node:fs';
        import { assembleCampaign } from './web/campaign_rollout.mjs';
        process.stdout.write(assembleCampaign(101, JSON.parse(readFileSync(process.argv[1]))));
        """,
        input
      ])

    assert encoded == CampaignSelfPlay.encode_episode(episode)
    assert summary == CampaignSelfPlay.summary(result)

    digest = Experience.digest(encoded)
    trace = Trace.campaign(101, strategic_guide, guide, options, digest)
    assert trace.verification == :experience_record

    last = List.last(slices)
    floors = Enum.flat_map(Enum.drop(slices, -1), & &1.floors) ++ last.trace.floors
    assert %{last.trace | floors: floors} == trace

    selected = Enum.map(strategic, &Enum.at(&1, 1))
    combats = Enum.map(tactical, fn combat -> Enum.map(combat.frames, &List.last/1) end)

    assert Trace.campaign_playback(101, selected, combats, summary) ==
             %{trace | verification: :recorded_actions}
  end
end
