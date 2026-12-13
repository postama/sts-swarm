defmodule SpireML.StrategicTest do
  use ExUnit.Case
  import ExUnit.CaptureIO

  alias SpireML.{Artifact, Native, Strategic, Trainer}
  alias SpireML.Strategic.Model
  alias SpireML.Tactical.Model, as: TacticalModel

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
        assert current.schema == previous.schema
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
    end)
  end

  @tag timeout: 120_000
  test "resumes Strategic and Tactical checkpoints and keeps Strategic replay on-policy" do
    root =
      Path.join(System.tmp_dir!(), "strategic-resume-test-#{System.unique_integer([:positive])}")

    on_exit(fn -> File.rm_rf!(root) end)
    spec = Map.put(spec(), "strategic_replay_rounds", 1)

    tactical = Strategic.initialize_tactical(1, spec["models"]["tactical"])

    {t_cfg, t_weights} =
      Native.serialize_model(
        tactical.state.model_state,
        spec["models"]["tactical"],
        "combat_value"
      )

    search_json = JSON.encode!(%{simulations: 1, depth: 2, exploration: 1.4})

    raw =
      Native.strategic_collect_episode_nif(
        JSON.encode!(spec["scenario"]),
        1,
        "random",
        "{}",
        <<>>,
        t_cfg,
        t_weights,
        search_json,
        spec["decision_limit"],
        spec["combat_limit"],
        false,
        true
      )

    row = hd(raw.strategic)
    prepared = %{action_count: row.action_count, data: row.frame}
    schema = Model.schema()
    config = spec["models"]["strategic"]
    compiler = Trainer.compiler_options(config["compiler"])
    network = Model.build(schema, config)

    preferred = Map.merge(row, %{prepared: prepared, advantage: 1.0})

    other = %{
      preferred
      | selected: rem(row.selected + 1, row.action_count),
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

    capture_io(fn ->
      assert %{experiment: experiment, rounds: [first, second]} =
               Strategic.run(spec, root, strategic_checkpoint: initial)

      assert Artifact.read(root, :strategic_experiment, experiment).initial_strategic_checkpoint ==
               initial

      first_checkpoint = Artifact.read(root, :strategic_checkpoint, first.strategic_checkpoint)
      assert first_checkpoint.previous_checkpoint == initial
      assert first_checkpoint.initial_parameters == parameters
      assert first_checkpoint.schema == schema
      assert first_checkpoint.replay_datasets == [first.data]

      strategic = Artifact.read(root, :strategic_checkpoint, second.strategic_checkpoint)
      tactical_ckpt = Artifact.read(root, :tactical_checkpoint, second.tactical_checkpoint)
      assert strategic.previous_checkpoint == first.strategic_checkpoint
      assert strategic.replay_datasets == [second.data]
      assert tactical_ckpt.replay_datasets == [second.data, first.data]
      assert tactical_ckpt.schema == TacticalModel.schema()
    end)
  end

  test "rejects overlapping paired evaluation and training seeds" do
    assert_raise ArgumentError, ~r/disjoint/, fn ->
      spec() |> Map.put("evaluation_seeds", [1, 2]) |> Strategic.run("unused")
    end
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
