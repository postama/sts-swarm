defmodule SpireML.StrategicTest do
  use ExUnit.Case
  import ExUnit.CaptureIO
  alias Spire.RunMap
  alias SpireML.{Artifact, Scenario, Strategic}

  test "strategic.v1.json uses the bundled board game maps" do
    spec = "experiments/strategic.v1.json" |> File.read!() |> :json.decode()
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
      assert %{id: id, rounds: [first, second], metrics: metrics} = Strategic.run(spec, root)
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

  test "rejects overlapping paired evaluation and training seeds" do
    assert_raise ArgumentError, ~r/disjoint/, fn ->
      spec() |> Map.put("evaluation_seeds", [1, 2]) |> Strategic.run("unused")
    end
  end

  defp spec do
    spec = "experiments/strategic.v1.json" |> File.read!() |> :json.decode()

    model = %{
      "compiler" => "evaluator",
      "seed" => 41,
      "width" => 4,
      "heads" => 1,
      "epochs" => 1,
      "batch_size" => 16,
      "learning_rate" => 0.003
    }

    search = %{"simulations" => 1, "depth" => 2, "rollout_weight" => 0.9}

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
    |> Map.merge(%{
      "training_seeds" => [[1, 1], [31, 31]],
      "evaluation_seeds" => [101, 101],
      "training_search" => search,
      "evaluation_search" => search,
      "workers" => 1,
      "models" => %{"strategic" => model, "tactical" => model}
    })
  end
end
