defmodule SpireML.Strategic do
  @moduledoc "Closed-loop campaign self-play, replay training, and paired-seed evaluation."

  alias SpireML.{Artifact, Manifest, Native, PolicyValue, Trainer}
  alias SpireML.Strategic.Model
  alias SpireML.Tactical

  def run(spec, root, checkpoints \\ []) when is_list(checkpoints) do
    validate!(spec)
    recipe_json = JSON.encode!(spec["scenario"])
    provenance = Map.put(Manifest.provenance(), :strategic_source, source_id())

    initial_strategic =
      load_checkpoint(root, checkpoints[:strategic_checkpoint], spec, :strategic)

    initial_tactical = load_checkpoint(root, checkpoints[:tactical_checkpoint], spec, :tactical)

    experiment =
      Artifact.write(root, :strategic_experiment, %{
        spec: spec,
        provenance: provenance,
        initial_strategic_checkpoint: checkpoint_id(initial_strategic),
        initial_tactical_checkpoint: checkpoint_id(initial_tactical)
      })

    training_search = search_json(spec["training_search"])
    evaluation_search = search_json(spec["evaluation_search"])
    [[first_seed, _] | _] = spec["training_seeds"]

    tactical =
      initial_tactical ||
        initialize_tactical(first_seed, spec["models"]["tactical"])

    initial_round = {initial_strategic, tactical, []}
    strategic_depth = strategic_replay_rounds(spec)
    tactical_depth = spec["replay_rounds"]
    replay_depth = max(strategic_depth, tactical_depth)

    {rounds, {strategic, tactical, _replay}} =
      spec["training_seeds"]
      |> Enum.with_index(1)
      |> Enum.map_reduce(initial_round, fn {seeds, round}, {strategic, tactical, replay} ->
        {strategy_mode, strategy_payload} =
          if strategic do
            {"sample",
             Native.serialize_model(
               strategic.state.model_state,
               spec["models"]["strategic"],
               "run_value"
             )}
          else
            {"random", {"{}", <<>>}}
          end

        tactical_payload =
          Native.serialize_model(
            tactical.state.model_state,
            spec["models"]["tactical"],
            "combat_value"
          )

        episodes =
          collect(
            recipe_json,
            seeds,
            strategy_mode,
            strategy_payload,
            tactical_payload,
            training_search,
            spec,
            false,
            true
          )

        rounds = %{
          strategic: Enum.flat_map(episodes, & &1.run.strategic),
          tactical:
            for(
              episode <- episodes,
              combat <- episode.run.combats,
              row <- combat.decisions,
              do: row
            )
        }

        previous = %{strategic: checkpoint_id(strategic), tactical: checkpoint_id(tactical)}
        metrics = summarize(episodes)

        IO.puts(
          "Round #{round} collected #{length(rounds.strategic)} run and #{length(rounds.tactical)} combat decisions"
        )

        data_id =
          Artifact.write(root, :strategic_trajectories, %{
            experiment: experiment,
            round: round,
            previous: previous,
            metrics: metrics,
            episodes: episodes
          })

        new = %{
          strategic: Enum.map(rounds.strategic, &to_example/1),
          tactical: Enum.map(rounds.tactical, &to_example/1)
        }

        replay = Enum.take([{data_id, new} | replay], replay_depth)

        strategic =
          fit(
            :strategic,
            strategic,
            Enum.take(replay, strategic_depth),
            spec,
            root,
            experiment,
            round
          )

        tactical =
          fit(
            :tactical,
            tactical,
            Enum.take(replay, tactical_depth),
            spec,
            root,
            experiment,
            round
          )

        result = %{
          data: data_id,
          strategic_checkpoint: checkpoint_id(strategic),
          tactical_checkpoint: checkpoint_id(tactical),
          metrics: metrics
        }

        {result, {strategic, tactical, replay}}
      end)

    unless checkpoint_id(strategic) && checkpoint_id(tactical) do
      raise ArgumentError,
            "campaign training produced no usable examples for one or both policies (experiment #{experiment})"
    end

    strategic_payload =
      Native.serialize_model(
        strategic.state.model_state,
        spec["models"]["strategic"],
        "run_value"
      )

    tactical_payload =
      Native.serialize_model(
        tactical.state.model_state,
        spec["models"]["tactical"],
        "combat_value"
      )

    strategies = [
      {:random, "random", {"{}", <<>>}},
      {:heuristic, "heuristic", {"{}", <<>>}},
      {:trained, "greedy", strategic_payload}
    ]

    evaluation =
      Map.new(strategies, fn {name, mode, payload} ->
        episodes =
          collect(
            recipe_json,
            spec["evaluation_seeds"],
            mode,
            payload,
            tactical_payload,
            evaluation_search,
            spec,
            true,
            false
          )

        {name, %{metrics: summarize(episodes), paired_runs: episodes}}
      end)

    payload = %{experiment: experiment, rounds: rounds, evaluation: evaluation}
    id = Artifact.write(root, :strategic_evaluation, payload)

    %{
      id: id,
      experiment: experiment,
      rounds: rounds,
      metrics: Map.new(evaluation, fn {name, data} -> {name, data.metrics} end)
    }
  end

  defp collect(
         recipe_json,
         [first, last],
         strategic_mode,
         {s_cfg, s_weights},
         {t_cfg, t_weights},
         search_json,
         spec,
         evaluation?,
         collect?
       ) do
    first..last
    |> Task.async_stream(
      fn seed ->
        raw =
          Native.strategic_collect_episode_nif(
            recipe_json,
            seed,
            strategic_mode,
            s_cfg,
            s_weights,
            t_cfg,
            t_weights,
            search_json,
            spec["decision_limit"],
            spec["combat_limit"],
            evaluation?,
            collect?
          )

        %{seed: seed, run: normalize_run(raw)}
      end,
      max_concurrency: spec["workers"],
      timeout: :infinity
    )
    |> Enum.map(fn {:ok, episode} -> episode end)
  end

  defp normalize_run(raw) do
    %{
      raw
      | status: String.to_existing_atom(raw.status),
        boss_clears: Map.new(raw.boss_clears, fn {k, v} -> {String.to_existing_atom(k), v} end)
    }
  end

  defp to_example(row) do
    row
    |> Map.put(:prepared, %{action_count: row.action_count, data: row.frame})
    |> Map.delete(:frame)
  end

  @doc "Aggregates campaign outcomes and decision counts. Offer rates use settled claims and skips."
  def summarize(episodes) do
    runs = Enum.map(episodes, & &1.run)
    combats = for run <- runs, combat <- run.combats, do: combat
    wins = Enum.count(combats, & &1.outcome.won)

    %{
      runs: length(runs),
      statuses: Enum.frequencies_by(runs, & &1.status),
      mean_floors_cleared: mean(runs, & &1.floors),
      boss_clears:
        Map.new([:exordium, :city, :beyond], fn act ->
          {act, Enum.count(runs, & &1.boss_clears[act])}
        end),
      full_run_wins: Enum.count(runs, & &1.won),
      combats: length(combats),
      combat_win_rate: if(combats == [], do: nil, else: wins / length(combats)),
      combat_mean_hp: mean(combats, & &1.outcome.hp),
      combat_mean_deck_size: mean(combats, & &1.deck_size),
      decision_mix: decision_mix(runs),
      preview_fallbacks: Enum.sum(Enum.map(runs, & &1.preview_fallbacks)),
      handoff_decisions: Enum.sum(Enum.map(runs, & &1.handoff_decisions))
    }
  end

  defp decision_mix(runs) do
    counts =
      Enum.reduce(runs, %{}, fn run, counts ->
        Map.merge(counts, Map.get(run, :decision_mix, %{}), fn _, left, right -> left + right end)
      end)

    card_claims = Map.get(counts, :card_claims, 0)
    card_offers = card_claims + Map.get(counts, :card_skips, 0)
    gold_claims = Map.get(counts, :gold_claims, 0)
    gold_offers = gold_claims + Map.get(counts, :gold_skips, 0)

    %{
      card_claims: card_claims,
      card_offers: card_offers,
      card_take_rate: rate(card_claims, card_offers),
      gold_claims: gold_claims,
      gold_offers: gold_offers,
      gold_claim_rate: rate(gold_claims, gold_offers),
      rests: Map.get(counts, :rests, 0),
      smiths: Map.get(counts, :smiths, 0),
      elites_entered: Map.get(counts, :elites_entered, 0),
      shop_buys: Map.get(counts, :shop_buys, 0),
      shop_removals: Map.get(counts, :shop_removals, 0)
    }
  end

  defp rate(_, 0), do: nil
  defp rate(claims, offers), do: claims / offers

  defp mean([], _fun), do: nil
  defp mean(items, fun), do: Enum.sum(Enum.map(items, fun)) / length(items)

  defp checkpoint_id(nil), do: nil
  defp checkpoint_id(trained), do: trained.checkpoint

  defp load_checkpoint(_root, nil, _spec, _kind), do: nil

  defp load_checkpoint(root, id, spec, kind) do
    {model, artifact_kind} = model_kind(kind)
    checkpoint = Artifact.read(root, artifact_kind, id)
    config = Map.fetch!(spec["models"], Atom.to_string(kind))
    compiler = Trainer.compiler_options(config["compiler"])
    {_, predict} = Axon.build(model.build(checkpoint.schema, config), compiler)
    state = Trainer.resume(checkpoint)
    %{checkpoint: id, schema: checkpoint.schema, state: state, predict: predict}
  end

  defp fit(kind, previous, replay, spec, root, experiment, round) do
    examples = Enum.flat_map(replay, fn {_, data} -> Map.fetch!(data, kind) end)

    if examples == [] do
      previous
    else
      {model, artifact_kind} = model_kind(kind)
      config = Map.fetch!(spec["models"], Atom.to_string(kind))
      compiler = Trainer.compiler_options(config["compiler"])
      examples = training_targets(kind, previous, examples, config["batch_size"])
      schema = (previous && previous.schema) || model.schema()

      network = model.build(schema, config)
      {_, predict} = Axon.build(network, compiler)

      {initial, state, losses} =
        Trainer.fit(
          model,
          network,
          examples,
          schema,
          config,
          compiler,
          previous && previous.state,
          round
        )

      checkpoint =
        Artifact.write(root, artifact_kind, %{
          experiment: experiment,
          dataset: replay |> hd() |> elem(0),
          replay_datasets: Enum.map(replay, &elem(&1, 0)),
          replay_decisions: length(examples),
          previous_checkpoint: checkpoint_id(previous),
          round: round,
          schema: schema,
          initial_parameters: Nx.serialize(initial.model_state),
          parameters: Nx.serialize(state.model_state),
          optimizer: Nx.serialize(state.optimizer_state),
          losses: losses
        })

      IO.puts("  #{kind} checkpoint #{checkpoint}")
      %{checkpoint: checkpoint, schema: schema, state: state, predict: predict}
    end
  end

  defp training_targets(:strategic, previous, examples, batch_size) when not is_nil(previous) do
    values =
      examples
      |> Enum.chunk_every(batch_size)
      |> Enum.flat_map(fn batch ->
        PolicyValue.predict_prepared(
          previous.predict,
          previous.state.model_state,
          previous.schema,
          Enum.map(batch, & &1.prepared),
          batch_size
        )
      end)
      |> Enum.map(& &1.value)

    Model.gae_targets(examples, values)
  end

  defp training_targets(_, _, examples, _), do: examples

  defp model_kind(:strategic), do: {Model, :strategic_checkpoint}
  defp model_kind(:tactical), do: {Tactical.Model, :tactical_checkpoint}

  @doc false
  def initialize_tactical(seed, config) do
    prepared = Native.tactical_init_frame(seed)
    schema = Tactical.Model.schema()
    compiler = Trainer.compiler_options(config["compiler"])
    Tactical.Model.initialize(prepared, schema, config, compiler)
  end

  defp search_json(config) do
    JSON.encode!(%{
      simulations: config["simulations"],
      depth: config["depth"],
      exploration: Map.get(config, "exploration", 1.4)
    })
  end

  defp strategic_replay_rounds(spec),
    do: Map.get(spec, "strategic_replay_rounds", spec["replay_rounds"])

  defp validate!(
         %{
           "version" => 1,
           "scenario" => %{"mode" => "run"} = recipe,
           "training_seeds" => [_ | _] = training,
           "evaluation_seeds" => evaluation
         } = spec
       ) do
    if recipe["character"] not in [nil, "ironclad"],
      do: raise(ArgumentError, "the v1 campaign recipe supports Ironclad")

    if recipe["act_four_unlocked"] == true,
      do: raise(ArgumentError, "strategic campaigns end after Act III")

    unless Enum.all?(
             ~w(workers replay_rounds decision_limit combat_limit),
             &(is_integer(spec[&1]) and spec[&1] > 0)
           ),
           do:
             raise(ArgumentError, "worker, replay and decision limits must be positive integers")

    strategic_depth = strategic_replay_rounds(spec)

    unless is_integer(strategic_depth) and strategic_depth > 0,
      do: raise(ArgumentError, "strategic_replay_rounds must be a positive integer")

    ranges =
      Enum.map([evaluation | training], fn
        [first, last]
        when is_integer(first) and first >= 0 and is_integer(last) and first <= last ->
          {first, last}

        _ ->
          raise ArgumentError, "expected inclusive nonnegative seed intervals"
      end)

    unless ranges
           |> Enum.sort()
           |> Enum.chunk_every(2, 1, :discard)
           |> Enum.all?(fn [{_, last}, {first, _}] -> last < first end),
           do:
             raise(
               ArgumentError,
               "strategic training and evaluation seed intervals must be disjoint"
             )

    for search <- [spec["training_search"], spec["evaluation_search"]] do
      unless Enum.all?(~w(simulations depth), &(is_integer(search[&1]) and search[&1] > 0)),
        do: raise(ArgumentError, "search requires positive simulation and depth limits")
    end

    for model <- Map.values(spec["models"]) do
      unless Enum.all?(~w(batch_size epochs), &(is_integer(model[&1]) and model[&1] > 0)),
        do: raise(ArgumentError, "batch size and epochs must be positive integers")
    end

    :ok
  end

  defp source_id do
    paths =
      Path.wildcard(Path.join(__DIR__, "{strategic,tactical}/**/*.ex")) ++
        Enum.map(
          ~w(strategic encoder model native policy_value trainer),
          &Path.join(__DIR__, &1 <> ".ex")
        )

    paths
    |> Enum.sort()
    |> Enum.map(&{Path.relative_to(&1, __DIR__), File.read!(&1)})
    |> Artifact.id()
  end
end
