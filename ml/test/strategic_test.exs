defmodule SpireML.StrategicTest do
  use ExUnit.Case
  import ExUnit.CaptureIO
  alias Spire.RunMap
  alias Spire.Content.BoardGame.Potions
  alias SpireML.{Artifact, Scenario, Strategic, Trainer}
  alias SpireML.Strategic.{Model, Runner}
  alias SpireML.Tactical.Model, as: TacticalModel

  test "strategic.v4.json uses the bundled board game maps" do
    spec = "experiments/strategic.v4.json" |> File.read!() |> :json.decode()
    assert spec["scenario"]["maps"] == "board_game"
    {run, _} = Scenario.build(spec["scenario"], 1)
    assert RunMap.room!(run.maps.exordium, "boss").row == 12
    assert RunMap.room!(run.maps.city, "boss").row == 9
    assert RunMap.room!(run.maps.beyond, "boss").row == 8
  end

  @tag timeout: 120_000
  test "trains both policies on the replay window and evaluates them on paired seeds" do
    root = Path.join(System.tmp_dir!(), "strategic-test-#{System.unique_integer([:positive])}")
    on_exit(fn -> File.rm_rf!(root) end)
    spec = spec()

    capture_io(fn ->
      assert %{id: id, experiment: experiment, rounds: [first, second], metrics: metrics} =
               Strategic.run(spec, root)

      assert Artifact.read(root, :strategic_experiment, experiment).initial_tactical_checkpoint ==
               nil

      assert Map.keys(metrics) |> Enum.sort() == [:heuristic, :random, :trained]

      for {field, kind} <- [
            strategic_checkpoint: :strategic_checkpoint,
            tactical_checkpoint: :tactical_checkpoint
          ] do
        previous = Artifact.read(root, kind, Map.fetch!(first, field))
        current = Artifact.read(root, kind, Map.fetch!(second, field))
        assert current.previous_checkpoint == Map.fetch!(first, field)
        assert current.replay_datasets == [second.data, first.data]
        assert current.replay_decisions > previous.replay_decisions
        assert current.initial_parameters == previous.parameters
        refute current.parameters == previous.parameters
        refute current.optimizer == previous.optimizer

        assert Enum.all?(previous.schema.vocabulary, fn {key, index} ->
                 current.schema.vocabulary[key] == index
               end)
      end

      data = Artifact.read(root, :strategic_trajectories, second.data)

      assert data.previous == %{
               strategic: first.strategic_checkpoint,
               tactical: first.tactical_checkpoint
             }

      assert [%{seed: 31, run: run}] = data.episodes
      assert run.strategic != []
      assert run.combats != []

      evaluation = Artifact.read(root, :strategic_evaluation, id).evaluation

      for {_name, %{paired_runs: [%{seed: 101}], metrics: metrics}} <- evaluation do
        assert metrics.runs == 1
        assert metrics.combats > 0
      end

      assert Enum.all?(evaluation, fn {_, data} ->
               Enum.map(data.paired_runs, & &1.seed) == [101]
             end)
    end)
  end

  @tag timeout: 120_000
  test "uses the saved Tactical guide in round one and continues its checkpoint" do
    root =
      Path.join(System.tmp_dir!(), "strategic-warm-test-#{System.unique_integer([:positive])}")

    on_exit(fn -> File.rm_rf!(root) end)

    spec =
      spec()
      |> Map.put("training_seeds", [[1, 1]])
      |> put_in(["scenario", "cards"], ["BGStrike_R", "BGInjury"])
      |> Map.put("training_search", %{
        "simulations" => 2,
        "depth" => 1
      })

    search = [
      simulations: 2,
      depth: 1,
      potion_pool: Potions.shuffled_deck(0)
    ]

    {run, rng} = Scenario.build(spec["scenario"], 1)

    play = fn guide ->
      Runner.play(run, rng, :random, guide, search, spec["decision_limit"],
        combat_limit: spec["combat_limit"]
      )
    end

    config = spec["models"]["tactical"]
    cold_start = Strategic.initialize_tactical(spec["scenario"], 1, config)
    fresh = play.(tactical_guide(cold_start))
    row = fresh.combats |> hd() |> Map.fetch!(:decisions) |> hd()
    prepared = TacticalModel.prepare(row.frame)
    schema = TacticalModel.schema([prepared])
    compiler = Trainer.compiler_options(config["compiler"])
    network = TacticalModel.build(schema, config)
    example = Map.put(row, :prepared, prepared)

    {{_, state, _}, _output} =
      with_io(fn ->
        Trainer.fit(TacticalModel, network, [example], schema, config, compiler, nil, 1)
      end)

    parameters = Nx.serialize(state.model_state)
    optimizer = Nx.serialize(state.optimizer_state)

    initial =
      Artifact.write(root, :tactical_checkpoint, %{
        schema: schema,
        parameters: parameters,
        optimizer: optimizer
      })

    {_, predict} = Axon.build(network, compiler)
    guided = play.(&TacticalModel.prediction(predict, state.model_state, schema, &1))

    capture_io(fn ->
      assert %{experiment: experiment, rounds: [first]} =
               Strategic.run(spec, root, tactical_checkpoint: initial)

      assert Artifact.read(root, :strategic_experiment, experiment).initial_tactical_checkpoint ==
               initial

      data = Artifact.read(root, :strategic_trajectories, first.data)
      assert data.previous == %{strategic: nil, tactical: initial}
      assert data.episodes == [%{seed: 1, run: guided}]

      next = Artifact.read(root, :tactical_checkpoint, first.tactical_checkpoint)
      assert next.previous_checkpoint == initial
      assert next.initial_parameters == parameters
      assert next.schema == schema

      {_, %{count: count}} = Nx.deserialize(optimizer)
      {_, %{count: next_count}} = Nx.deserialize(next.optimizer)
      batches = ceil(next.replay_decisions / config["batch_size"])
      assert Nx.to_number(next_count) == Nx.to_number(count) + batches * config["epochs"]
    end)
  end

  test "rejects overlapping paired evaluation and training seeds" do
    assert_raise ArgumentError, ~r/disjoint/, fn ->
      spec() |> Map.put("evaluation_seeds", [1, 2]) |> Strategic.run("unused")
    end
  end

  @tag timeout: 120_000
  test "resumes Strategic from round one and keeps its replay on-policy alongside Tactical replay" do
    root =
      Path.join(System.tmp_dir!(), "strategic-resume-test-#{System.unique_integer([:positive])}")

    on_exit(fn -> File.rm_rf!(root) end)
    spec = Map.put(spec(), "strategic_replay_rounds", 1)
    {run, rng} = Scenario.build(spec["scenario"], 1)

    search = [
      simulations: 1,
      depth: 2,
      potion_pool: Potions.shuffled_deck(0)
    ]

    tactical = Strategic.initialize_tactical(spec["scenario"], 1, spec["models"]["tactical"])
    guide = tactical_guide(tactical)

    play = fn strategy ->
      Runner.play(run, rng, strategy, guide, search, spec["decision_limit"],
        combat_limit: spec["combat_limit"]
      )
    end

    random = play.(:random)
    row = hd(random.strategic)
    prepared = Model.prepare(row.frame)
    schema = Model.schema([prepared])
    config = spec["models"]["strategic"]
    compiler = Trainer.compiler_options(config["compiler"])
    network = Model.build(schema, config)

    preferred = Map.merge(row, %{prepared: prepared, advantage: 1.0})

    other = %{
      preferred
      | selected: rem(row.selected + 1, length(row.frame.actions)),
        advantage: -1.0
    }

    {{_, state, _}, _output} =
      with_io(fn ->
        Trainer.fit(
          Model,
          network,
          [preferred, other],
          schema,
          config,
          compiler,
          nil,
          1
        )
      end)

    parameters = Nx.serialize(state.model_state)
    optimizer = Nx.serialize(state.optimizer_state)

    initial =
      Artifact.write(root, :strategic_checkpoint, %{
        schema: schema,
        parameters: parameters,
        optimizer: optimizer
      })

    {_, predict} = Axon.build(network, compiler)
    sampled = play.({:sample, &Model.prediction(predict, state.model_state, schema, &1)})
    refute sampled.strategic == random.strategic

    capture_io(fn ->
      assert %{experiment: experiment, rounds: [first, second]} =
               Strategic.run(spec, root, strategic_checkpoint: initial)

      assert Artifact.read(root, :strategic_experiment, experiment).initial_strategic_checkpoint ==
               initial

      data = Artifact.read(root, :strategic_trajectories, first.data)
      assert data.previous == %{strategic: initial, tactical: nil}
      assert data.episodes == [%{seed: 1, run: sampled}]

      first_checkpoint = Artifact.read(root, :strategic_checkpoint, first.strategic_checkpoint)
      assert first_checkpoint.previous_checkpoint == initial
      assert first_checkpoint.initial_parameters == parameters
      assert first_checkpoint.schema == schema
      assert first_checkpoint.replay_datasets == [first.data]

      {_, %{count: count}} = Nx.deserialize(optimizer)
      {_, %{count: next_count}} = Nx.deserialize(first_checkpoint.optimizer)
      batches = ceil(first_checkpoint.replay_decisions / config["batch_size"])
      assert Nx.to_number(next_count) == Nx.to_number(count) + batches * config["epochs"]

      strategic = Artifact.read(root, :strategic_checkpoint, second.strategic_checkpoint)
      tactical = Artifact.read(root, :tactical_checkpoint, second.tactical_checkpoint)
      assert strategic.previous_checkpoint == first.strategic_checkpoint
      assert strategic.schema == schema
      assert strategic.replay_datasets == [second.data]
      assert tactical.replay_datasets == [second.data, first.data]

      second_data = Artifact.read(root, :strategic_trajectories, second.data)
      assert [%{run: %{strategic: decisions}}] = second_data.episodes
      assert strategic.replay_decisions == length(decisions)
    end)
  end

  test "rejects invalid Strategic replay depths" do
    for depth <- [0, -1, 1.5, nil] do
      assert_raise ArgumentError, ~r/strategic_replay_rounds must be a positive integer/, fn ->
        spec() |> Map.put("strategic_replay_rounds", depth) |> Strategic.run("unused")
      end
    end
  end

  test "summarizes card and gold claims per offer and counts other run decisions" do
    run = %{
      status: :lost,
      floors: 2,
      won: false,
      boss_clears: %{},
      combats: [],
      preview_fallbacks: 0,
      handoff_decisions: 0
    }

    first = %{card_claims: 1, gold_claims: 2, rests: 1, elites_entered: 1, shop_buys: 2}
    second = %{card_claims: 2, card_skips: 3, gold_skips: 2, smiths: 2, shop_removals: 1}
    episodes = for mix <- [first, second], do: %{run: Map.put(run, :decision_mix, mix)}

    assert Strategic.summarize(episodes).decision_mix == %{
             card_claims: 3,
             card_offers: 6,
             card_take_rate: 0.5,
             gold_claims: 2,
             gold_offers: 4,
             gold_claim_rate: 0.5,
             rests: 1,
             smiths: 2,
             elites_entered: 1,
             shop_buys: 2,
             shop_removals: 1
           }

    assert %{card_take_rate: nil, gold_claim_rate: nil} = Strategic.summarize([]).decision_mix
  end

  defp tactical_guide(tactical) do
    &TacticalModel.prediction(tactical.predict, tactical.state.model_state, tactical.schema, &1)
  end

  defp spec do
    spec = "experiments/strategic.v4.json" |> File.read!() |> :json.decode()

    model = %{
      "compiler" => "evaluator",
      "seed" => 41,
      "width" => 4,
      "heads" => 1,
      "epochs" => 1,
      "batch_size" => 16,
      "learning_rate" => 0.003
    }

    search = %{"simulations" => 1, "depth" => 2}

    tiny_act = %{
      "start" => "start",
      "rooms" => [["start", 0, "combat"], ["boss", 1, "boss"]],
      "paths" => [["start", "boss"]]
    }

    tiny_acts = %{"exordium" => tiny_act, "city" => tiny_act, "beyond" => tiny_act}

    scenario =
      spec["scenario"]
      |> Map.delete("maps")
      |> Map.merge(%{"cards" => ["BGInjury"], "acts" => tiny_acts})

    spec
    |> Map.put("scenario", scenario)
    |> Map.delete("strategic_replay_rounds")
    |> Map.merge(%{
      "training_seeds" => [[1, 1], [31, 31]],
      "evaluation_seeds" => [101, 101],
      "replay_rounds" => 2,
      "training_search" => search,
      "evaluation_search" => search,
      "workers" => 1,
      "models" => %{"strategic" => model, "tactical" => model}
    })
  end
end
