defmodule SpireML.Export do
  @moduledoc "Exports a Tactical checkpoint and native reference frames as one immutable bundle."

  alias SpireML.{Artifact, Native, Trainer}
  alias SpireML.Export.Graph
  alias SpireML.Tactical.Model

  @files ~w(schema.json parity_fixtures.json weights.bin)

  def run(checkpoint_id, out, options \\ []) do
    root = Keyword.get(options, :root, "artifacts")
    compiler = Keyword.get(options, :compiler, "exla")
    checkpoint = Artifact.read(root, :tactical_checkpoint, checkpoint_id)
    experiment = Artifact.read(root, :tactical_experiment, checkpoint.experiment)
    %{"width" => width, "heads" => heads} = config = experiment.spec["model"]
    layers = Map.get(config, "layers", 1)
    parameters = Nx.deserialize(checkpoint.parameters)
    tensors = Graph.parameters(parameters)
    schema = checkpoint.schema

    metadata =
      schema
      |> Map.drop([:kind])
      |> Map.merge(%{
        bundle_version: 2,
        width: width,
        heads: heads,
        layers: layers,
        vocab_size: elem(Nx.shape(parameters.data["mechanics_tags"]["kernel"]), 0),
        checkpoint_sha256: checkpoint_id,
        experiment_sha256: checkpoint.experiment,
        source_provenance: experiment.provenance,
        reference_compiler: compiler,
        search:
          Map.take(
            Map.get(experiment.spec, "search", %{}),
            ~w(depth exploration simulations)
          ),
        inputs: Graph.inputs(),
        outputs: Graph.outputs(),
        reserved_indices: %{padding: 0, unknown: 1},
        weights: Enum.map(tensors, fn {name, _, shape, _} -> %{name: name, shape: shape} end)
      })

    network = Model.build(schema, config)
    compiler_options = Trainer.compiler_options(compiler)
    {_, predict} = Axon.build(network, compiler_options)
    fixtures = fixtures(predict, parameters, schema, network, compiler_options)

    contents = [
      canonical_json(metadata),
      canonical_json(fixtures),
      Enum.map(tensors, &elem(&1, 3))
    ]

    publish(out, contents)
  end

  defp fixtures(predict, parameters, schema, network, compiler) do
    frames =
      Native.tactical_export_frames_nif()
      |> Enum.map(fn f ->
        %{
          character: String.to_existing_atom(f.character),
          encounter: f.encounter,
          seed: f.seed,
          search_seed: f.search_seed,
          initial_combat: f.initial_combat_json,
          combat: f.combat_json,
          deck: f.deck,
          actions: f.actions_json,
          prepared: %{action_count: f.action_count, data: f.frame}
        }
      end)

    prepared = Enum.map(frames, & &1.prepared)

    %{
      frames:
        Enum.map(frames, fn %{prepared: item} = frame ->
          frame
          |> Map.delete(:prepared)
          |> Map.merge(reference(predict, parameters, schema, [item]))
        end),
      batch: reference(predict, parameters, schema, prepared),
      adam: adam_reference(predict, parameters, schema, prepared, network, compiler)
    }
  end

  defp adam_reference(predict, parameters, schema, prepared, network, compiler) do
    examples =
      Enum.with_index(prepared, fn frame, index ->
        count = frame.action_count

        policy =
          for action <- 0..(count - 1), do: if(action == rem(index, count), do: 1.0, else: 0.0)

        %{prepared: frame, policy: policy, value: [rem(index, 2), index / 4]}
      end)

    {inputs, labels} = batch = Model.batch(examples, schema)
    optimizer = Trainer.adam(0.003, eps_root: 0.0)
    {init, update} = Axon.Loop.train_step(network, &Model.loss/2, optimizer)
    state = Nx.Defn.jit(init, compiler).(batch, parameters)
    updated = Nx.Defn.jit(update, compiler).(batch, state).model_state
    loss = Nx.Defn.jit(&Model.loss/2, compiler)

    gradient =
      Nx.Defn.jit(
        fn params ->
          Nx.Defn.grad(params, &Model.loss(labels, predict.(&1, inputs)))
        end,
        compiler
      ).(parameters)

    predictions = Model.predict_prepared(predict, updated, schema, prepared, length(prepared))

    %{
      inputs_from: "batch",
      gradient: encode_weights(gradient),
      post_weights: encode_weights(adam_on_gradient(optimizer, parameters, gradient, compiler)),
      labels: Nx.to_list(labels),
      pre_loss: Nx.to_number(loss.(labels, predict.(parameters, inputs))),
      post_loss: Nx.to_number(loss.(labels, predict.(updated, inputs))),
      policy: Enum.map(predictions, & &1.policy),
      value: Enum.map(predictions, & &1.value)
    }
  end

  @doc false
  def adam_on_gradient({init, update}, parameters, gradient, compiler) do
    step =
      Nx.Defn.jit(
        fn data, gradient ->
          {updates, _state} = update.(gradient, init.(data), data)
          Polaris.Updates.apply_updates(data, updates)
        end,
        compiler
      )

    %{parameters | data: step.(parameters.data, gradient.data)}
  end

  defp encode_weights(parameters),
    do: parameters |> Graph.parameters() |> Enum.map_join(&elem(&1, 3)) |> Base.encode64()

  defp reference(predict, parameters, schema, prepared) do
    inputs = Model.inputs(prepared, schema)
    predictions = Model.predict_prepared(predict, parameters, schema, prepared, length(prepared))

    %{
      inputs: Map.new(inputs, fn {name, tensor} -> {name, Nx.to_list(tensor)} end),
      policy: Enum.map(predictions, & &1.policy),
      value: Enum.map(predictions, & &1.value)
    }
  end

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

    descriptor =
      Enum.map_join(files, fn {name, bytes} -> "#{name} #{Artifact.digest(bytes)}\n" end)

    digest = Artifact.digest(descriptor)
    files = [{"descriptor.txt", descriptor} | files]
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
