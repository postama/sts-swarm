defmodule SpireSwarm.Launch.Seeds do
  @moduledoc false

  def collect_ancestor_training_ranges(parent_revision, experiments) when is_list(experiments) do
    ancestor_ranges(parent_revision, fn -> lineage_index(experiments) end)
  end

  defp ancestor_ranges(revision, _index) when revision in [nil, ""],
    do: %{ranges: [], complete: true, missing: []}

  defp ancestor_ranges(revision, index) do
    {producers, fresh} = index.()
    walk_ancestors(revision, producers, fresh, MapSet.new(), %{}, [], true)
  end

  defp lineage_index(experiments) do
    Enum.reduce(experiments, {%{}, MapSet.new()}, fn
      %{"manifest" => %{"phase" => "train"} = manifest} = run, {producers, fresh} ->
        produced = get_in(run, ["training", "model_revision"])

        producers =
          if is_binary(produced), do: Map.put_new(producers, produced, run), else: producers

        fresh =
          case manifest do
            %{"round" => 1, "launch_mode" => "fresh", "model_revision" => revision}
            when is_binary(revision) ->
              MapSet.put(fresh, revision)

            _ ->
              fresh
          end

        {producers, fresh}

      _, index ->
        index
    end)
  end

  defp walk_ancestors(nil, _producers, _fresh, _visited, buckets, missing, complete),
    do: finish_ranges(buckets, missing, complete)

  defp walk_ancestors(revision, producers, fresh, visited, buckets, missing, complete) do
    cond do
      MapSet.member?(visited, revision) ->
        finish_ranges(buckets, [%{"kind" => "cycle", "revision" => revision} | missing], false)

      not Map.has_key?(producers, revision) and MapSet.member?(fresh, revision) ->
        finish_ranges(buckets, missing, complete)

      not Map.has_key?(producers, revision) ->
        finish_ranges(
          buckets,
          [%{"kind" => "missing_checkpoint", "revision" => revision} | missing],
          false
        )

      true ->
        run = Map.fetch!(producers, revision)
        m = run["manifest"]
        series = m["series_id"]
        round = m["round"]
        range = training_range(m)
        bucket = Map.get(buckets, series, %{up_to_round: round, ranges: []})

        bucket = %{
          bucket
          | up_to_round: max(bucket.up_to_round, round),
            ranges: if(range, do: [range | bucket.ranges], else: bucket.ranges)
        }

        buckets = Map.put(buckets, series, bucket)
        visited = MapSet.put(visited, revision)

        cond do
          round > 1 and is_binary(m["model_revision"]) ->
            walk_ancestors(
              m["model_revision"],
              producers,
              fresh,
              visited,
              buckets,
              missing,
              complete
            )

          round > 1 ->
            finish_ranges(
              buckets,
              [%{"kind" => "missing_checkpoint", "revision" => nil} | missing],
              false
            )

          m["launch_mode"] == "fresh" ->
            finish_ranges(buckets, missing, complete)

          m["launch_mode"] == "resume" and is_binary(m["parent_model_revision"]) ->
            if m["model_revision"] && m["model_revision"] != m["parent_model_revision"],
              do:
                finish_ranges(
                  buckets,
                  [
                    %{"kind" => "missing_checkpoint", "revision" => m["model_revision"]} | missing
                  ],
                  false
                ),
              else:
                walk_ancestors(
                  m["parent_model_revision"],
                  producers,
                  fresh,
                  visited,
                  buckets,
                  missing,
                  complete
                )

          true ->
            finish_ranges(
              buckets,
              [%{"kind" => "historical_ancestor", "seriesId" => series} | missing],
              false
            )
        end
    end
  end

  defp finish_ranges(buckets, missing, complete) do
    ranges =
      Enum.flat_map(buckets, fn {series, bucket} ->
        merge_ranges(bucket.ranges)
        |> Enum.map(&Map.merge(&1, %{"seriesId" => series, "upToRound" => bucket.up_to_round}))
      end)

    %{ranges: ranges, complete: complete, missing: Enum.reverse(missing)}
  end

  def series_held_out_coverage(experiments) do
    index = lineage_index(experiments)

    experiments
    |> Enum.filter(&(&1["manifest"]["phase"] == "train"))
    |> Enum.group_by(& &1["manifest"]["series_id"], & &1["manifest"])
    |> Map.new(fn {series_id, manifests} ->
      latest = Enum.max_by(manifests, & &1["round"])
      {series_id, seed_coverage(latest, fn -> index end)}
    end)
  end

  def held_out_seed_coverage(config, experiments \\ []) do
    seed_coverage(config, fn -> lineage_index(experiments) end)
  end

  defp seed_coverage(config, index) do
    round = config["round"] || 1
    own_start = config["start_seed"] - config["chunk_count"] * (round - 1)
    own_end = own_start + config["chunk_count"] * config["rounds"] - 1

    own =
      if safe_range?(own_start, own_end), do: %{"start" => own_start, "end" => own_end}, else: nil

    ancestry =
      if config["launch_mode"] == "resume" or config["parent_model_revision"],
        do: ancestor_ranges(config["parent_model_revision"], index),
        else: %{
          ranges: [],
          complete: config["launch_mode"] == "fresh",
          missing:
            if(config["launch_mode"] == "fresh", do: [], else: [%{"kind" => "historical_launch"}])
        }

    eval_runs = config["eval_runs"] || 0
    eval = seed_range(config["eval_start_seed"], eval_runs)

    overlaps =
      if eval do
        own_overlap =
          if own && overlap?(eval, own),
            do: [%{"source" => "self", "start" => own["start"], "end" => own["end"]}],
            else: []

        ancestor_overlaps =
          for range <- ancestry.ranges,
              overlap?(eval, range),
              do: Map.put(range, "source", "ancestor")

        own_overlap ++ ancestor_overlaps
      else
        []
      end

    status =
      cond do
        eval_runs == 0 -> "disabled"
        overlaps != [] -> "overlap"
        ancestry.complete -> "disjoint"
        true -> "unknown"
      end

    %{
      status: status,
      ownRange: own,
      evalRange: eval,
      overlaps: overlaps,
      ancestorRanges: ancestry.ranges,
      ancestryComplete: ancestry.complete,
      missing: ancestry.missing
    }
  end

  def launch_issue(config, experiments \\ []) do
    cond do
      config["launch_mode"] == "fresh" and
          (not is_integer(config["init_seed"]) or config["init_seed"] < 0) ->
        {"init-seed", "Enter a non-negative whole number for the initialization seed."}

      config["launch_mode"] == "resume" and is_nil(config["parent_model_revision"]) ->
        {"starting", "Choose a learned checkpoint to resume."}

      not safe_range?(
        config["start_seed"] - config["chunk_count"] * ((config["round"] || 1) - 1),
        config["start_seed"] - config["chunk_count"] * ((config["round"] || 1) - 1) +
          config["chunk_count"] * config["rounds"] - 1
      ) ->
        {"seed",
         "Lower the training start seed, runs per round, or number of rounds so every seed is in range."}

      rem(config["width"], config["heads"]) != 0 ->
        {"heads", "Heads must divide Width evenly."}

      is_integer(config["eval_runs"]) and config["eval_runs"] > 0 ->
        if seed_range(config["eval_start_seed"], config["eval_runs"]) do
          config
          |> Map.put_new("launch_mode", "fresh")
          |> held_out_seed_coverage(experiments)
          |> eval_overlap_issue()
        else
          {"eval-start-seed",
           "Lower the evaluation start seed or run count so every seed is in range."}
        end

      true ->
        nil
    end
  end

  defp eval_overlap_issue(%{overlaps: []}), do: nil

  defp eval_overlap_issue(%{overlaps: [overlap | _]}) do
    if overlap["source"] == "self",
      do:
        {"eval-start-seed",
         "Evaluation seeds must be outside the training range (#{overlap["start"]}–#{overlap["end"]})."},
      else:
        {"eval-start-seed",
         "Evaluation seeds overlap ancestor training seeds (#{overlap["start"]}–#{overlap["end"]} from #{overlap["seriesId"]})."}
  end

  def training_range(m), do: seed_range(m["start_seed"], m["chunk_count"])

  def seed_range(start, count) when is_integer(start) and is_integer(count) and count > 0 do
    ending = start + count - 1
    if safe_range?(start, ending), do: %{"start" => start, "end" => ending}
  end

  def seed_range(_start, _count), do: nil

  def safe_range?(start, ending),
    do:
      is_integer(start) and start >= 0 and start <= 9_007_199_254_740_991 and is_integer(ending) and
        ending >= start and ending <= 9_007_199_254_740_991

  def overlap?(a, b), do: a["start"] <= b["end"] and a["end"] >= b["start"]

  def merge_ranges(ranges) do
    ranges
    |> Enum.sort_by(& &1["start"])
    |> Enum.reduce([], fn range, acc ->
      case acc do
        [%{"end" => ending} = prev | rest] ->
          if range["start"] <= ending + 1,
            do: [%{prev | "end" => max(ending, range["end"])} | rest],
            else: [range | acc]

        _ ->
          [range | acc]
      end
    end)
    |> Enum.reverse()
  end
end
