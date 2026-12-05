defmodule SpireML.Export do
  @moduledoc "Exports a Tactical checkpoint and native reference frames as one immutable bundle."

  alias Spire.Codec
  alias SpireML.{Artifact, Trainer}
  alias SpireML.Export.{Graph, ONNX}
  alias SpireML.Tactical.{Benchmark, Model, Position}
  alias SpireTactical.Features

  @files ~w(model.onnx schema.json parity_fixtures.json weights.bin)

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
      |> Map.update!(
        :vocabulary,
        &Map.new(&1, fn {category, index} -> {Features.category_key(category), index} end)
      )
      |> Map.merge(%{
        bundle_version: 2,
        width: width,
        heads: heads,
        layers: layers,
        vocab_size: elem(Nx.shape(parameters.data["mechanics_tags"]["kernel"]), 0),
        opset: ONNX.opset(),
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
      Graph.encode(tensors, width, heads, layers),
      canonical_json(metadata),
      canonical_json(fixtures),
      Enum.map(tensors, &elem(&1, 3))
    ]

    publish(out, contents)
  end

  defp fixtures(predict, parameters, schema, network, compiler) do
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
      batch: reference(predict, parameters, schema, prepared),
      adam: adam_reference(predict, parameters, schema, prepared, network, compiler)
    }
  end

  defp adam_reference(predict, parameters, schema, prepared, network, compiler) do
    examples =
      Enum.with_index(prepared, fn actions, index ->
        count = length(actions.actions)

        policy =
          for action <- 0..(count - 1), do: if(action == rem(index, count), do: 1.0, else: 0.0)

        %{prepared: actions, policy: policy, value: [rem(index, 2), index / 4]}
      end)

    {inputs, labels} = batch = Model.batch(examples, schema)
    optimizer = Polaris.Optimizers.adam(learning_rate: 0.003, eps_root: 0.0)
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
    # Materialize the shared input so the optimizer comparison is independent of
    # forward/backward rounding near Adam's epsilon.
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
