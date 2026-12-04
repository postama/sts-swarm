defmodule SpireML.Export do
  @moduledoc "Exports a Tactical checkpoint and native reference frames as one immutable bundle."

  alias Spire.Codec
  alias SpireML.{Artifact, Trainer}
  alias SpireML.Export.{Graph, ONNX}
  alias SpireML.Tactical.{Benchmark, Model, Position}
  alias SpireTactical.Features

  @files ~w(model.onnx schema.json parity_fixtures.json)

  def run(checkpoint_id, out, options \\ []) do
    root = Keyword.get(options, :root, "artifacts")
    compiler = Keyword.get(options, :compiler, "exla")
    checkpoint = Artifact.read(root, :tactical_checkpoint, checkpoint_id)
    experiment = Artifact.read(root, :tactical_experiment, checkpoint.experiment)
    %{"width" => width, "heads" => heads} = config = experiment.spec["model"]
    parameters = Nx.deserialize(checkpoint.parameters)
    schema = checkpoint.schema

    metadata =
      schema
      |> Map.update!(
        :vocabulary,
        &Map.new(&1, fn {category, index} -> {Features.category_key(category), index} end)
      )
      |> Map.merge(%{
        bundle_version: 1,
        width: width,
        heads: heads,
        opset: ONNX.opset(),
        checkpoint_sha256: checkpoint_id,
        experiment_sha256: checkpoint.experiment,
        source_provenance: experiment.provenance,
        reference_compiler: compiler,
        search: experiment.spec["search"],
        inputs: Graph.inputs(),
        outputs: Graph.outputs(),
        reserved_indices: %{padding: 0, unknown: 1}
      })

    {_, predict} = Axon.build(Model.build(schema, config), Trainer.compiler_options(compiler))
    fixtures = fixtures(predict, parameters, schema)

    contents = [
      Graph.encode(parameters, width, heads),
      canonical_json(metadata),
      canonical_json(fixtures)
    ]

    publish(out, contents)
  end

  defp fixtures(predict, parameters, schema) do
    cases =
      Benchmark.cases(:act_one, [101], :multi_character)
      |> Enum.group_by(& &1.character)
      |> then(fn grouped ->
        for {character, index} <- Enum.with_index([:ironclad, :silent, :defect, :watcher]),
            do: Enum.at(grouped[character], index)
      end)

    frames =
      Enum.map(cases, fn test_case ->
        combat = to_play(test_case.combat)
        frame = Position.frame(combat)

        %{
          character: test_case.character,
          encounter: test_case.variant,
          seed: test_case.seed,
          search_seed: test_case.rng.state,
          initial_combat: Codec.encode_combat(test_case.combat),
          combat: Codec.encode_combat(combat),
          deck: test_case.deck,
          actions:
            Enum.map(frame.actions, fn reference ->
              combat
              |> Spire.ModelObservation.engine_action(reference)
              |> Codec.encode_combat_action()
            end),
          prepared: Model.prepare(frame)
        }
      end)

    prepared = Enum.map(frames, & &1.prepared)

    %{
      frames:
        Enum.map(frames, fn %{prepared: items} = frame ->
          frame
          |> Map.delete(:prepared)
          |> Map.merge(reference(predict, parameters, schema, [items]))
        end),
      batch: reference(predict, parameters, schema, prepared)
    }
  end

  defp to_play(%{phase: :play} = combat), do: combat

  defp to_play(combat) do
    %{actions: [action | _]} = Position.observe(combat)
    combat |> Position.step(action) |> to_play()
  end

  defp reference(predict, parameters, schema, prepared) do
    inputs = Model.inputs(prepared, schema)
    predictions = Model.predict_prepared(predict, parameters, schema, prepared, length(prepared))

    %{
      inputs: Map.new(inputs, fn {name, tensor} -> {name, Nx.to_list(tensor)} end),
      policy: Enum.map(predictions, & &1.policy),
      value: Enum.map(predictions, & &1.value)
    }
  end

  # Map enumeration order can vary across BEAM invocations, including when keys
  # and values are identical. Sort JSON object keys before hashing file bytes.
  defp canonical_json(map) when is_map(map) do
    entries =
      map
      |> Enum.map(fn {key, value} -> {to_string(key), value} end)
      |> Enum.sort()
      |> Enum.map(fn {key, value} -> [JSON.encode_to_iodata!(key), ?:, canonical_json(value)] end)

    [?{, Enum.intersperse(entries, ?,), ?}]
  end

  defp canonical_json(list) when is_list(list),
    do: [?[, Enum.intersperse(Enum.map(list, &canonical_json/1), ?,), ?]]

  defp canonical_json(value), do: JSON.encode_to_iodata!(value)

  defp publish(out, contents) do
    files = Enum.zip(@files, Enum.map(contents, &IO.iodata_to_binary/1))
    hashes = Enum.map(files, fn {name, bytes} -> [name, " ", Artifact.digest(bytes), "\n"] end)
    digest = hashes |> IO.iodata_to_binary() |> Artifact.digest()
    bundle = Path.join(out, digest)

    File.mkdir_p!(out)
    temporary = Path.join(out, ".#{Base.url_encode64(:crypto.strong_rand_bytes(12))}.tmp")
    File.mkdir!(temporary)

    try do
      Enum.each(files, fn {name, bytes} -> File.write!(Path.join(temporary, name), bytes) end)

      case File.rename(temporary, bundle) do
        :ok ->
          :ok

        {:error, reason} when reason in [:eexist, :enotempty] ->
          Enum.each(files, fn {name, bytes} -> ^bytes = File.read!(Path.join(bundle, name)) end)

        {:error, reason} ->
          raise File.Error, reason: reason, action: "publish bundle", path: bundle
      end

      %{path: bundle, sha256: digest}
    after
      File.rm_rf!(temporary)
    end
  end
end
