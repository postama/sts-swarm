defmodule SpireML.Tactical.Experiment do
  @moduledoc "Local combat self-play, accelerated policy/value training, and paired evaluation."

  alias Spire.RNG
  alias SpireML.{Artifact, Manifest}
  alias SpireML.Tactical.{Baseline, Benchmark, Model, Position, Search, Trajectory}

  def run(spec, root) do
    validate!(spec)
    model = spec["model"]
    compiler = compiler_options(model["compiler"])
    search = search_options(spec["search"])
    limit = spec["decision_limit"]
    test_cases = cases(spec["evaluation_seeds"])

    provenance = Map.put(Manifest.provenance(), :tactical_source, source_id())
    experiment = Artifact.write(root, :tactical_experiment, %{spec: spec, provenance: provenance})

    rounds =
      Enum.reduce(spec["training_seeds"], [], fn seeds, previous ->
        round = length(previous) + 1

        guide =
          case previous do
            [] -> :uniform
            [trained | _] -> guide(trained.predict, trained.state.model_state, trained.schema)
          end

        {episodes, counts} = collect(cases(seeds), guide, search, limit)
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

        examples =
          Enum.map(
            rows,
            &%{prepared: Model.prepare(&1.frame), policy: &1.policy, value: &1.value}
          )

        schema =
          if previous == [],
            do: Model.schema(Enum.map(examples, & &1.prepared)),
            else: hd(previous).schema

        network = Model.build(schema, model)
        {_, predict} = Axon.build(network, compiler)
        start = if previous == [], do: nil, else: hd(previous).state
        {initial, state, losses} = fit(network, examples, schema, model, compiler, start, round)

        checkpoint =
          Artifact.write(root, :tactical_checkpoint, %{
            experiment: experiment,
            dataset: data_id,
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
            losses: losses
          }
          | previous
        ]
      end)

    final = hd(rounds)
    first = List.last(rounds)
    before = guide(first.predict, first.initial.model_state, first.schema)
    after_training = guide(final.predict, final.state.model_state, final.schema)

    policies = [
      random: fn _ -> &Baseline.random/2 end,
      greedy: fn _ -> &Baseline.greedy/2 end,
      unguided_mcts: search_policy(:uniform, search),
      initialized_policy: direct_policy(before),
      trained_policy: direct_policy(after_training),
      initialized_mcts: search_policy(before, search),
      trained_mcts: search_policy(after_training, search)
    ]

    metrics =
      Map.new(policies, fn {name, policy} ->
        {elapsed, metrics} = :timer.tc(fn -> Benchmark.evaluate(test_cases, policy, limit) end)
        IO.puts("#{name} evaluated in #{Float.round(elapsed / 1_000_000, 2)} s")
        {name, metrics}
      end)

    rounds =
      rounds
      |> Enum.reverse()
      |> Enum.map(&Map.take(&1, [:checkpoint, :data, :counts, :losses]))

    result = %{experiment: experiment, rounds: rounds, metrics: metrics}
    Map.put(result, :id, Artifact.write(root, :tactical_evaluation, result))
  end

  defp collect(cases, guide, search, limit) do
    Enum.reduce(cases, {[], %{completed: 0, wins: 0, truncated: 0}}, fn test_case,
                                                                        {rows, counts} ->
      case Trajectory.collect(test_case, guide, search, limit) do
        {:ok, episode, outcome} ->
          counts = Map.update!(counts, :completed, &(&1 + 1))
          counts = Map.update!(counts, :wins, &(&1 + if(outcome.won, do: 1, else: 0)))
          {[episode | rows], counts}

        {:truncated, _} ->
          {rows, Map.update!(counts, :truncated, &(&1 + 1))}
      end
    end)
  end

  defp fit(network, examples, schema, config, compiler, start, round) do
    optimizer = Polaris.Optimizers.adam(learning_rate: config["learning_rate"])
    {init, update} = Axon.Loop.train_step(network, &Model.loss/2, optimizer, seed: config["seed"])
    update = Nx.Defn.jit(update, compiler)
    {shuffled, _} = RNG.shuffle(RNG.new(config["seed"] + round), examples)

    batches =
      shuffled
      |> Enum.chunk_every(config["batch_size"])
      |> Enum.map(&Model.batch(&1, schema))

    initial = start || Nx.Defn.jit(init, compiler).(hd(batches), Axon.ModelState.empty())

    {losses, state} =
      Enum.map_reduce(1..config["epochs"], initial, fn epoch, state ->
        state = %{state | i: Nx.tensor(0), loss: Nx.tensor(0.0)}

        state =
          Enum.reduce(batches, state, fn batch, state ->
            # Axon overwrites these fields. Fixed input shapes avoid extra EXLA compilations.
            state = %{state | y_true: Nx.tensor(0.0), y_pred: Nx.tensor(0.0)}
            update.(batch, state)
          end)

        loss = Nx.to_number(state.loss)
        IO.puts("  Epoch #{epoch} loss #{Float.round(loss, 5)}")
        {loss, state}
      end)

    {initial, state, losses}
  end

  defp guide(predict, parameters, schema), do: &Model.prediction(predict, parameters, schema, &1)

  defp direct_policy(guide) do
    fn _ ->
      fn combat, rng ->
        frame = Position.frame(combat)
        {action, _} = frame.actions |> Enum.zip(guide.(frame).policy) |> Enum.max_by(&elem(&1, 1))
        {action, rng}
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

  defp cases([first, last]),
    do: Enum.flat_map(Benchmark.suites(), &Benchmark.cases(&1, first..last))

  defp search_options(config) do
    [
      simulations: config["simulations"],
      depth: config["depth"],
      exploration: config["exploration"]
    ]
  end

  defp compiler_options("evaluator"), do: [compiler: Nx.Defn.Evaluator]

  defp compiler_options("exla") do
    unless Code.ensure_loaded?(EXLA),
      do: raise(ArgumentError, "set MIX_ENV=accelerated to use the EXLA CPU compiler")

    [compiler: EXLA, client: :host]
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
    [
      Path.expand("../encoder.ex", __DIR__),
      Path.expand("../model.ex", __DIR__) | Path.wildcard(Path.join(__DIR__, "*.ex"))
    ]
    |> Enum.map(fn path -> {Path.basename(path), File.read!(path)} end)
    |> Artifact.id()
  end
end
