defmodule SpireML.Experiment do
  @moduledoc "Fits and scores immutable supervised Phase 0 experiments."
  alias SpireML.{Artifact, Dataset, Encoder, Manifest, Model}

  def train(spec, root, dataset_id) do
    dataset = Artifact.read(root, :dataset, dataset_id)

    %{spec: dataset_spec, provenance: provenance} =
      Artifact.read(root, :dataset_spec, dataset.spec)

    true = dataset_spec == spec["dataset"]
    true = Manifest.compatible?(provenance)
    train = root |> Dataset.read_split(dataset, "train") |> Dataset.examples()
    config = spec["model"]
    schema = Encoder.schema(train)
    compiler = compiler_options(config)

    experiment =
      Artifact.write(root, :experiment, %{
        manifest: spec,
        provenance: provenance,
        dataset: dataset_id,
        encoder: schema,
        training_source: Manifest.training_source()
      })

    mean = train |> Enum.map(& &1.labels) |> Enum.zip_with(&mean/1)

    checkpoints =
      for seed <- config["seeds"],
          batches = train |> seeded_order(seed) |> batches(schema, config["batch_size"]),
          kind <- [:attention, :pooled] do
        model = Model.build(kind, schema, config)
        optimizer = Polaris.Optimizers.adam(learning_rate: config["learning_rate"])

        {initialize, update} = Axon.Loop.train_step(model, &Model.loss/2, optimizer, seed: seed)

        IO.puts("Training #{kind}, seed #{seed}")

        {elapsed, state} =
          :timer.tc(fn ->
            update
            |> Axon.Loop.loop(initialize)
            |> Axon.Loop.run(
              batches,
              Axon.ModelState.empty(),
              [epochs: config["epochs"], strict?: false] ++ compiler
            )
            |> Map.fetch!(:step_state)
          end)

        id =
          Artifact.write(root, :checkpoint, %{
            experiment: experiment,
            kind: kind,
            seed: seed,
            epoch: config["epochs"],
            parameters: Nx.serialize(state.model_state),
            optimizer: Nx.serialize(state.optimizer_state)
          })

        IO.puts("  #{id} (#{Float.round(elapsed / 1_000_000, 2)} s)")
        id
      end

    Artifact.write(root, :training, %{
      experiment: experiment,
      checkpoints: checkpoints,
      mean: mean
    })
  end

  def evaluate(spec, root, training_id) do
    %{experiment: experiment, checkpoints: checkpoints, mean: mean} =
      Artifact.read(root, :training, training_id)

    %{
      manifest: ^spec,
      provenance: provenance,
      dataset: dataset_id,
      encoder: schema,
      training_source: training_source
    } = Artifact.read(root, :experiment, experiment)

    true = Manifest.compatible?(provenance)
    true = training_source == Manifest.training_source()
    dataset = Artifact.read(root, :dataset, dataset_id)
    config = spec["model"]
    compiler = compiler_options(config)

    models =
      Enum.map(checkpoints, fn hash ->
        %{experiment: ^experiment, kind: kind, seed: seed, parameters: params} =
          Artifact.read(root, :checkpoint, hash)

        {_, predict} = kind |> Model.build(schema, config) |> Axon.build(compiler)
        {{kind, seed}, predict, Nx.deserialize(params)}
      end)

    slices =
      dataset.splits
      |> Map.keys()
      |> Enum.reject(&(&1 == "train"))
      |> Map.new(fn split ->
        rows = Dataset.read_split(root, dataset, split)
        examples = Dataset.examples(rows)
        batches = batches(examples, schema, config["batch_size"])
        actual = Enum.map(examples, & &1.labels)
        baseline = metrics(actual, List.duplicate(mean, length(actual)))

        metrics =
          Map.new(models, fn {key, predict, params} ->
            predictions =
              Enum.flat_map(batches, fn {inputs, _} ->
                params |> predict.(inputs) |> Nx.to_list() |> Enum.map(&prediction/1)
              end)

            {key, metrics(actual, predictions)}
          end)

        coverage =
          Enum.reduce(rows, %{decisions: 0, chance: 0, unsupported: 0}, fn row, totals ->
            Map.merge(totals, row.counts, fn _key, a, b -> a + b end)
          end)

        result = %{
          examples: length(examples),
          coverage: coverage,
          base_rate: baseline,
          models: metrics
        }

        {split, result}
      end)

    %{
      id: Artifact.write(root, :evaluation, %{training: training_id, slices: slices}),
      slices: slices
    }
  end

  def batches(examples, schema, size) do
    examples
    |> Stream.chunk_every(size)
    |> Enum.map(fn batch ->
      inputs = Enum.map(batch, &Encoder.prepare(&1.observation, &1.action))
      labels = Enum.map(batch, &Encoder.normalized_labels(&1.labels))
      {Encoder.batch(inputs, schema), Nx.tensor(labels, type: :f32)}
    end)
  end

  defp compiler_options(%{"compiler" => "exla"}) do
    unless Code.ensure_loaded?(EXLA),
      do: raise(ArgumentError, "use MIX_ENV=accelerated for the EXLA manifest")

    [compiler: EXLA, client: :host]
  end

  defp compiler_options(config) do
    case Map.get(config, "compiler", "evaluator") do
      "evaluator" -> [compiler: Nx.Defn.Evaluator]
      other -> raise ArgumentError, "unknown model compiler #{inspect(other)}"
    end
  end

  defp seeded_order(items, seed), do: Spire.RNG.shuffle(Spire.RNG.new(seed), items) |> elem(0)

  defp prediction([player_hp, player_block, enemy_hp, enemy_block, logit]) do
    p =
      if logit >= 0,
        do: 1 / (1 + :math.exp(-logit)),
        else: :math.exp(logit) / (1 + :math.exp(logit))

    Enum.zip_with(
      [player_hp, player_block, enemy_hp, enemy_block, p],
      Encoder.label_scales(),
      &Kernel.*/2
    )
  end

  defp metrics(actual, predicted) do
    columns =
      Enum.zip_with(actual, predicted, fn [_, _, _, _, label] = expected,
                                          [_, _, _, _, prob] = values ->
        errors = Enum.zip_with(Enum.take(expected, 4), Enum.take(values, 4), &abs(&1 - &2))
        errors ++ [(prob - label) * (prob - label)]
      end)

    [player_hp, player_block, enemy_hp, enemy_block, defeat] = Enum.zip_with(columns, &mean/1)

    %{
      player_hp_mae: player_hp,
      player_block_mae: player_block,
      enemy_hp_mae: enemy_hp,
      enemy_block_mae: enemy_block,
      defeat_brier: defeat,
      mean_mae: mean([player_hp, player_block, enemy_hp, enemy_block])
    }
  end

  defp mean(values), do: Enum.sum(values) / length(values)
end
