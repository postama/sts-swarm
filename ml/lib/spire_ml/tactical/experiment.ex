defmodule SpireML.Tactical.Experiment do
  @moduledoc "Local combat self-play, accelerated policy/value training, and paired evaluation."

  alias Spire.RNG
  alias SpireML.{Artifact, Manifest, Trainer}
  alias SpireML.Tactical.{Baseline, Benchmark, Inference, Model, Position, Search, Trajectory}

  def evaluate_checkpoint(spec, root, checkpoint_id, suites) do
    validate!(spec)
    checkpoint = Artifact.read(root, :tactical_checkpoint, checkpoint_id)
    model = spec["model"]
    schema = checkpoint.schema

    {_, predict} =
      Axon.build(Model.build(schema, model), Trainer.compiler_options(model["compiler"]))

    search = search_options(spec["search"])
    weight = Map.get(spec["search"], "rollout_weight", 0.0)
    encounters = encounter_set(Map.get(spec, "encounters", "original"))
    test_cases = cases(spec["evaluation_seeds"], encounters, suites)
    limit = spec["decision_limit"]
    workers = Map.get(spec, "workers", 1)
    parameters = Nx.deserialize(checkpoint.parameters)

    metrics =
      Inference.with_guide({predict, parameters, schema}, workers, fn guide ->
        %{
          greedy: evaluate(:greedy, test_cases, fn _ -> &Baseline.greedy/2 end, limit, workers),
          rollout_mcts:
            evaluate(:rollout_mcts, test_cases, search_policy(:uniform, search), limit, workers),
          trained_policy:
            evaluate(:trained_policy, test_cases, direct_policy(guide), limit, workers),
          trained_mcts:
            evaluate(
              :trained_mcts,
              test_cases,
              search_policy(rollout_guide(guide, weight), search),
              limit,
              workers
            )
        }
      end)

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
    search = search_options(spec["search"])
    rollout_weight = Map.get(spec["search"], "rollout_weight", 0.0)
    cold_start = cold_start_guide(spec["search"])
    limit = spec["decision_limit"]
    workers = Map.get(spec, "workers", 1)
    replay_rounds = Map.get(spec, "replay_rounds", 1)
    encounters = encounter_set(Map.get(spec, "encounters", "original"))
    test_cases = cases(spec["evaluation_seeds"], encounters)

    provenance = Map.put(Manifest.provenance(), :tactical_source, source_id())
    experiment = Artifact.write(root, :tactical_experiment, %{spec: spec, provenance: provenance})

    rounds =
      Enum.reduce(spec["training_seeds"], [], fn seeds, previous ->
        round = length(previous) + 1

        training_suites =
          if encounters == :multi_character, do: [:act_one], else: Benchmark.suites()

        training_cases = cases(seeds, encounters, training_suites)

        {episodes, counts} =
          case previous do
            [] ->
              collect(training_cases, cold_start, search, limit, workers)

            [trained | _] ->
              Inference.with_guide(inference_model(trained, trained.state), workers, fn guide ->
                collect(
                  training_cases,
                  rollout_guide(guide, rollout_weight),
                  search,
                  limit,
                  workers
                )
              end)
          end

        rows = Enum.flat_map(episodes, & &1)

        IO.puts(
          "Round #{round} collected #{length(rows)} decisions from #{counts.completed} combats"
        )

        data_id =
          Artifact.write(root, :tactical_trajectories, %{
            experiment: experiment,
            round: round,
            previous_policy: if(previous != [], do: hd(previous).checkpoint),
            counts: counts,
            episodes: episodes
          })

        new_examples =
          Enum.map(
            rows,
            &%{prepared: Model.prepare(&1.frame), policy: &1.policy, value: &1.value}
          )

        replay = Enum.take(previous, replay_rounds - 1)
        examples = new_examples ++ Enum.flat_map(replay, & &1.examples)

        schema =
          if previous == [],
            do: Model.schema(Enum.map(examples, & &1.prepared)),
            else: hd(previous).schema

        network = Model.build(schema, model)
        {_, predict} = Axon.build(network, compiler)
        start = if previous == [], do: nil, else: hd(previous).state

        {initial, state, losses} =
          Trainer.fit(Model, network, examples, schema, model, compiler, start, round)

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
            predict: predict,
            initial: initial,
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
    first = List.last(rounds)

    metrics = %{
      random: evaluate(:random, test_cases, fn _ -> &Baseline.random/2 end, limit, workers),
      greedy: evaluate(:greedy, test_cases, fn _ -> &Baseline.greedy/2 end, limit, workers),
      unguided_mcts:
        evaluate(:unguided_mcts, test_cases, search_policy(:uniform, search), limit, workers)
    }

    metrics =
      [
        {first, first.initial, :initialized_policy, :initialized_mcts},
        {final, final.state, :trained_policy, :trained_mcts}
      ]
      |> Enum.reduce(metrics, fn {round, checkpoint, policy_name, search_name}, metrics ->
        Inference.with_guide(inference_model(round, checkpoint), workers, fn guide ->
          Map.merge(metrics, %{
            policy_name =>
              evaluate(policy_name, test_cases, direct_policy(guide), limit, workers),
            search_name =>
              evaluate(
                search_name,
                test_cases,
                search_policy(rollout_guide(guide, rollout_weight), search),
                limit,
                workers
              )
          })
        end)
      end)

    rounds =
      rounds
      |> Enum.reverse()
      |> Enum.map(&Map.take(&1, [:checkpoint, :data, :counts, :replay_decisions, :losses]))

    result = %{experiment: experiment, rounds: rounds, metrics: metrics}
    Map.put(result, :id, Artifact.write(root, :tactical_evaluation, result))
  end

  defp collect(cases, guide, search, limit, workers) do
    cases
    |> Task.async_stream(&Trajectory.collect(&1, guide, search, limit),
      max_concurrency: workers,
      timeout: :infinity
    )
    |> Enum.reduce({[], %{completed: 0, wins: 0, truncated: 0}}, fn {:ok, episode},
                                                                    {rows, counts} ->
      case episode do
        {:ok, episode, outcome} ->
          counts = Map.update!(counts, :completed, &(&1 + 1))
          counts = Map.update!(counts, :wins, &(&1 + if(outcome.won, do: 1, else: 0)))
          {[episode | rows], counts}

        {:truncated, _, _} ->
          {rows, Map.update!(counts, :truncated, &(&1 + 1))}
      end
    end)
  end

  defp evaluate(name, test_cases, policy, limit, workers) do
    {elapsed, metrics} =
      :timer.tc(fn -> Benchmark.evaluate(test_cases, policy, limit, workers) end)

    IO.puts("#{name} evaluated in #{Float.round(elapsed / 1_000_000, 2)} s")
    metrics
  end

  defp inference_model(round, checkpoint),
    do: {round.predict, checkpoint.model_state, round.schema}

  defp rollout_guide(guide, weight) when weight == 0, do: guide
  defp rollout_guide(guide, weight), do: {:rollout, guide, weight}

  defp cold_start_guide(config) do
    case Map.fetch(config, "cold_start_rollout_weight") do
      :error ->
        :uniform

      {:ok, weight} when is_number(weight) and weight >= 0 and weight <= 1 ->
        {:uniform, weight / 1}

      {:ok, _weight} ->
        raise ArgumentError, "cold_start_rollout_weight must be between 0 and 1"
    end
  end

  defp direct_policy(guide) do
    fn _ ->
      fn combat, rng ->
        frame = Position.frame(combat)
        scores = guide.(frame).policy
        best = Enum.max(scores)
        ties = for {action, score} <- Enum.zip(frame.actions, scores), score == best, do: action

        case ties do
          [action] -> {action, rng}
          _ -> rng |> RNG.shuffle(ties) |> then(fn {[action | _], rng} -> {action, rng} end)
        end
      end
    end
  end

  defp search_policy(guide, options) do
    fn test_case ->
      fn combat, rng ->
        case Position.observe(combat).actions do
          [action] ->
            {action, rng}

          _ ->
            {result, rng} = Search.run(combat, test_case.deck, rng, guide, options)
            {result.action, rng}
        end
      end
    end
  end

  defp cases([first, last], encounters, suites \\ Benchmark.suites()),
    do: Enum.flat_map(suites, &Benchmark.cases(&1, first..last, encounters))

  defp encounter_set("original"), do: :original
  defp encounter_set("expanded"), do: :expanded
  defp encounter_set("multi_character"), do: :multi_character

  defp search_options(config) do
    [
      simulations: config["simulations"],
      depth: config["depth"],
      exploration: config["exploration"],
      root_preview_weight: Map.get(config, "root_preview_weight", 0.0),
      prove_lethal: Map.get(config, "prove_lethal", false),
      greedy_after_turn: Map.get(config, "greedy_after_turn", :infinity)
    ]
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
      Enum.map(~w(encoder model policy_value trainer), &Path.expand("../#{&1}.ex", __DIR__))

    portable = Path.expand("../../../portable/tactical/*.ex", __DIR__)

    (shared ++
       Enum.sort_by(
         Path.wildcard(Path.join(__DIR__, "*.ex")) ++ Path.wildcard(portable),
         &Path.basename/1
       ))
    |> Enum.map(fn path -> {Path.basename(path), File.read!(path)} end)
    |> then(&Artifact.id({&1, Manifest.feature_source()}))
  end
end
