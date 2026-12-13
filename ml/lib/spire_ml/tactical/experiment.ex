defmodule SpireML.Tactical.Experiment do
  @moduledoc "Local combat self-play, accelerated policy/value training, and paired evaluation."

  alias SpireML.{Artifact, Manifest, Native, Trainer}
  alias SpireML.Tactical.{Benchmark, Model}

  def evaluate_checkpoint(spec, root, checkpoint_id, suites) do
    validate!(spec)
    checkpoint = Artifact.read(root, :tactical_checkpoint, checkpoint_id)
    model = spec["model"]
    search_json = search_json(spec["search"])
    seeds = spec["evaluation_seeds"]
    limit = spec["decision_limit"]
    workers = Map.get(spec, "workers", 1)
    parameters = Nx.deserialize(checkpoint.parameters)
    payload = Native.serialize_model(parameters, model, "combat_value")

    metrics = %{
      greedy: evaluate(:greedy, suites, seeds, "greedy", nil, search_json, limit, workers),
      trained_policy:
        evaluate(
          :trained_policy,
          suites,
          seeds,
          "direct_policy",
          payload,
          search_json,
          limit,
          workers
        ),
      trained_mcts:
        evaluate(:trained_mcts, suites, seeds, "mcts", payload, search_json, limit, workers)
    }

    result = %{
      checkpoint: checkpoint_id,
      spec: spec,
      suites: suites,
      provenance: Map.put(Manifest.provenance(), :tactical_source, source_id()),
      metrics: metrics
    }

    Map.put(result, :id, Artifact.write(root, :tactical_evaluation, result))
  end

  def run(spec, root) do
    validate!(spec)
    model = spec["model"]
    compiler = Trainer.compiler_options(model["compiler"])
    search_json = search_json(spec["search"])
    limit = spec["decision_limit"]
    workers = Map.get(spec, "workers", 1)
    replay_rounds = Map.get(spec, "replay_rounds", 1)
    eval_seeds = spec["evaluation_seeds"]

    provenance = Map.put(Manifest.provenance(), :tactical_source, source_id())
    experiment = Artifact.write(root, :tactical_experiment, %{spec: spec, provenance: provenance})

    schema = Model.schema()
    init_frame = Native.tactical_init_frame(hd(hd(spec["training_seeds"])))
    initialized = Model.initialize(init_frame, schema, model, compiler)

    rounds =
      Enum.reduce(spec["training_seeds"], [], fn [first, last], previous ->
        round = length(previous) + 1
        current = List.first(previous, initialized)
        payload = Native.serialize_model(current.state.model_state, model, "combat_value")

        {episodes, counts} = collect(first..last, payload, search_json, limit, workers)
        rows = Enum.flat_map(episodes, & &1)

        IO.puts(
          "Round #{round} collected #{length(rows)} decisions from #{counts.completed} combats"
        )

        data_id =
          Artifact.write(root, :tactical_trajectories, %{
            experiment: experiment,
            round: round,
            previous_policy: current.checkpoint,
            counts: counts,
            episodes: episodes
          })

        new_examples =
          Enum.map(rows, fn row ->
            %{
              prepared: %{action_count: row.action_count, data: row.frame},
              policy: row.policy,
              value: row.value
            }
          end)

        replay = Enum.take(previous, replay_rounds - 1)
        examples = new_examples ++ Enum.flat_map(replay, & &1.examples)

        {initial, state, losses} =
          Trainer.fit(
            Model,
            initialized.network,
            examples,
            schema,
            model,
            compiler,
            current.state,
            round
          )

        checkpoint =
          Artifact.write(root, :tactical_checkpoint, %{
            experiment: experiment,
            dataset: data_id,
            replay_datasets: [data_id | Enum.map(replay, & &1.data)],
            replay_decisions: length(examples),
            round: round,
            schema: schema,
            initial_parameters: Nx.serialize(initial.model_state),
            parameters: Nx.serialize(state.model_state),
            optimizer: Nx.serialize(state.optimizer_state),
            losses: losses
          })

        IO.puts("Round #{round} checkpoint #{checkpoint}")

        [
          %{
            predict: initialized.predict,
            state: state,
            schema: schema,
            checkpoint: checkpoint,
            data: data_id,
            counts: counts,
            examples: new_examples,
            replay_decisions: length(examples),
            losses: losses
          }
          | previous
            |> Enum.with_index(1)
            |> Enum.map(fn {previous_round, age} ->
              if age < replay_rounds - 1,
                do: previous_round,
                else: Map.delete(previous_round, :examples)
            end)
        ]
      end)

    final = hd(rounds)
    suites = Benchmark.suites()
    init_payload = Native.serialize_model(initialized.state.model_state, model, "combat_value")
    final_payload = Native.serialize_model(final.state.model_state, model, "combat_value")

    metrics = %{
      random: evaluate(:random, suites, eval_seeds, "random", nil, search_json, limit, workers),
      greedy: evaluate(:greedy, suites, eval_seeds, "greedy", nil, search_json, limit, workers),
      initialized_policy:
        evaluate(
          :initialized_policy,
          suites,
          eval_seeds,
          "direct_policy",
          init_payload,
          search_json,
          limit,
          workers
        ),
      initialized_mcts:
        evaluate(
          :initialized_mcts,
          suites,
          eval_seeds,
          "mcts",
          init_payload,
          search_json,
          limit,
          workers
        ),
      trained_policy:
        evaluate(
          :trained_policy,
          suites,
          eval_seeds,
          "direct_policy",
          final_payload,
          search_json,
          limit,
          workers
        ),
      trained_mcts:
        evaluate(
          :trained_mcts,
          suites,
          eval_seeds,
          "mcts",
          final_payload,
          search_json,
          limit,
          workers
        )
    }

    rounds =
      rounds
      |> Enum.reverse()
      |> Enum.map(&Map.take(&1, [:checkpoint, :data, :counts, :replay_decisions, :losses]))

    result = %{experiment: experiment, rounds: rounds, metrics: metrics}
    Map.put(result, :id, Artifact.write(root, :tactical_evaluation, result))
  end

  defp collect(seeds, {cfg_json, weights}, search_json, limit, workers) do
    seeds
    |> Task.async_stream(
      fn seed ->
        Native.tactical_collect_seed_nif(seed, cfg_json, weights, search_json, limit)
      end,
      max_concurrency: workers,
      timeout: :infinity
    )
    |> Stream.flat_map(fn {:ok, eps} -> eps end)
    |> Enum.reduce({[], %{completed: 0, wins: 0, truncated: 0}}, fn episode, {rows, counts} ->
      if episode.completed do
        counts = Map.update!(counts, :completed, &(&1 + 1))
        counts = Map.update!(counts, :wins, &(&1 + if(episode.outcome.won, do: 1, else: 0)))
        {[episode.decisions | rows], counts}
      else
        {rows, Map.update!(counts, :truncated, &(&1 + 1))}
      end
    end)
  end

  defp evaluate(name, suites, seeds, policy_mode, payload, search_json, limit, workers) do
    {elapsed, metrics} =
      :timer.tc(fn ->
        Benchmark.evaluate(suites, seeds, policy_mode, payload, search_json, limit, workers)
      end)

    IO.puts("#{name} evaluated in #{Float.round(elapsed / 1_000_000, 2)} s")
    metrics
  end

  defp search_json(config) do
    JSON.encode!(%{
      simulations: config["simulations"],
      depth: config["depth"],
      exploration: Map.get(config, "exploration", 1.4)
    })
  end

  defp validate!(%{
         "version" => 1,
         "training_seeds" => [_ | _] = train,
         "evaluation_seeds" => test
       }) do
    intervals =
      [test | train]
      |> Enum.sort()
      |> Enum.map(fn [first, last]
                     when is_integer(first) and is_integer(last) and first <= last ->
        {first, last}
      end)

    unless Enum.chunk_every(intervals, 2, 1, :discard)
           |> Enum.all?(fn [{_, last}, {first, _}] -> last < first end) do
      raise ArgumentError, "tactical training and evaluation seed intervals must be disjoint"
    end
  end

  defp source_id do
    shared =
      Enum.map(
        ~w(encoder model native policy_value trainer),
        &Path.expand("../#{&1}.ex", __DIR__)
      )

    (shared ++ Enum.sort_by(Path.wildcard(Path.join(__DIR__, "*.ex")), &Path.basename/1))
    |> Enum.map(fn path -> {Path.basename(path), File.read!(path)} end)
    |> then(&Artifact.id({&1, Manifest.feature_source()}))
  end
end
