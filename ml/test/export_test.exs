defmodule SpireML.ExportTest do
  use ExUnit.Case, async: true

  alias SpireML.{Artifact, Export}
  alias SpireML.Tactical.{Benchmark, Model, Position}

  test "publishes deterministic weights and schema and preserves checkpoint metadata and fixture inputs" do
    root = Path.join(System.tmp_dir!(), "spire-export-test-#{System.unique_integer([:positive])}")
    on_exit(fn -> File.rm_rf!(root) end)
    config = %{"width" => 8, "heads" => 2, "layers" => 2}
    [%{combat: combat} | _] = Benchmark.cases(:lethal, [1])
    prepared = combat |> Position.frame() |> Model.prepare()
    schema = Model.schema([prepared])
    {init, _} = Axon.build(Model.build(schema, config), seed: 5)
    parameters = init.(Model.inputs([prepared], schema), Axon.ModelState.empty())
    provenance = %{git_revision: "test-source"}

    experiment =
      Artifact.write(root, :tactical_experiment, %{
        spec: %{"model" => config, "search" => %{"depth" => 32, "training_note" => "internal"}},
        provenance: provenance
      })

    checkpoint =
      Artifact.write(root, :tactical_checkpoint, %{
        experiment: experiment,
        schema: schema,
        parameters: Nx.serialize(parameters)
      })

    first = Export.run(checkpoint, Path.join(root, "one"), root: root, compiler: "evaluator")
    second = Export.run(checkpoint, Path.join(root, "two"), root: root, compiler: "evaluator")

    assert first.sha256 == second.sha256

    assert first ==
             Export.run(checkpoint, Path.join(root, "one"), root: root, compiler: "evaluator")

    files = ~w(descriptor.txt parity_fixtures.json schema.json weights.bin)
    assert Enum.sort(File.ls!(first.path)) == files
    assert Enum.sort(File.ls!(second.path)) == files

    for file <- files do
      assert File.read!(Path.join(first.path, file)) == File.read!(Path.join(second.path, file))
    end

    schema_json = first.path |> Path.join("schema.json") |> File.read!()
    assert String.starts_with?(schema_json, ~s({"bundle_version":2,"checkpoint_sha256":))

    metadata = JSON.decode!(schema_json)
    assert metadata["search"] == %{"depth" => 32}
    assert metadata["checkpoint_sha256"] == checkpoint
    assert metadata["experiment_sha256"] == experiment
    assert metadata["source_provenance"] == %{"git_revision" => "test-source"}
    assert Map.take(metadata, ~w(width heads layers)) == config

    assert metadata["vocabulary"] ==
             Map.new(schema.vocabulary, fn {key, index} ->
               {SpireTactical.Features.category_key(key), index}
             end)

    assert File.stat!(Path.join(first.path, "weights.bin")).size ==
             Enum.sum(Enum.map(metadata["weights"], &(4 * Enum.product(&1["shape"]))))

    fixtures = first.path |> Path.join("parity_fixtures.json") |> File.read!() |> JSON.decode!()
    assert Enum.map(fixtures["frames"], & &1["character"]) == ~w(ironclad silent defect watcher)
    assert fixtures["adam"]["inputs_from"] == "batch"
    assert length(fixtures["adam"]["labels"]) == 4
    assert fixtures["adam"]["post_loss"] < fixtures["adam"]["pre_loss"]

    for frame <- fixtures["frames"] do
      [policy] = frame["policy"]
      assert length(policy) == length(frame["actions"])
      assert_in_delta Enum.sum(policy), 1.0, 1.0e-6
      assert [[_, _]] = frame["value"]
    end
  end
end
