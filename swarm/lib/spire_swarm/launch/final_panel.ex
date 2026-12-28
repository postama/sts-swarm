defmodule SpireSwarm.Launch.FinalPanel do
  @moduledoc false
  alias SpireSwarm.{Launch, Protocol}

  import SpireSwarm.Launch.Seeds,
    only: [
      collect_ancestor_training_ranges: 2,
      merge_ranges: 1,
      overlap?: 2,
      safe_range?: 2,
      seed_range: 2,
      training_range: 1
    ]

  def inspect_panel(series_id, opts, runs) do
    panel = opts["panel"] || %{}
    selected = opts["checkpoints"] || %{}
    entries = final_eval_entries(series_id, runs)

    %{
      "checkpoints" =>
        compatible_checkpoints(
          latest_series_manifest(series_id, runs),
          runs,
          Launch.learned_models(runs)
        ),
      "suggestedStartSeed" => suggest_start_seed(series_id, panel["eval_runs"] || 8, runs),
      "coverage" => coverage(series_id, panel, runs, selected),
      "issue" => issue(series_id, panel, runs, selected),
      "conflict" => conflict(opts["record"] || %{}, entries["baseline"], entries["candidate"])
    }
  end

  def validate_reservation(series_id, panel, runs) do
    if latest_series_manifest(series_id, runs),
      do: panel_validation_reply(issue(series_id, panel, runs)),
      else: %{
        "ok" => false,
        "error" => "SERIES_INCOMPLETE",
        "message" => "Series training manifests are unavailable."
      }
  end

  defp panel_validation_reply(nil), do: %{"ok" => true}

  defp panel_validation_reply({field, message}),
    do: %{"ok" => false, "error" => "INVALID_FINAL_PANEL", "field" => field, "message" => message}

  def prepare_comparison(series_id, panel, baseline_rev, candidate_rev, engine, runs) do
    series = latest_series_manifest(series_id, runs)

    checkpoints =
      Map.new(
        compatible_checkpoints(series, runs, Launch.learned_models(runs)),
        &{&1["digest"], &1}
      )

    baseline = checkpoints[baseline_rev]
    candidate = checkpoints[candidate_rev]
    selected = %{"baseline" => baseline_rev, "candidate" => candidate_rev}

    cond do
      is_nil(series) ->
        %{"ok" => false, "error" => "SERIES_INCOMPLETE"}

      is_nil(baseline) or is_nil(candidate) or baseline_rev == candidate_rev ->
        %{"ok" => false, "error" => "CHECKPOINT_UNAVAILABLE"}

      issue = issue(series_id, panel, runs, selected) ->
        panel_validation_reply(issue)

      true ->
        %{
          "ok" => true,
          "baseline" => baseline,
          "candidate" => candidate,
          "manifests" => prepare_manifests(series, panel, baseline, candidate, engine),
          "coverage" => coverage(series_id, panel, runs, selected)
        }
    end
  end

  def plan_reconciliation(record, runs, engine) do
    series = record["series_id"]

    plan_reconciliation(
      record,
      latest_series_manifest(series, runs),
      final_eval_entries(series, runs),
      engine
    )
  end

  def conflicts(panels, runs) do
    for {series, record} <- panels,
        entries = final_eval_entries(series, runs),
        conflict = conflict(record, entries["baseline"], entries["candidate"]),
        into: %{},
        do: {series, conflict}
  end

  defp latest_series_manifest(series_id, runs) do
    runs
    |> Enum.filter(
      &((&1["manifest"] || %{})["series_id"] == series_id and
          (&1["manifest"] || %{})["phase"] == "train")
    )
    |> Enum.max_by(&get_in(&1, ["manifest", "round"]), fn -> nil end)
    |> case do
      nil -> nil
      entry -> entry["manifest"]
    end
  end

  defp final_eval_entries(series_id, runs) do
    runs
    |> Enum.filter(
      &((&1["manifest"] || %{})["series_id"] == series_id and
          (&1["manifest"] || %{})["eval_panel"] == "final")
    )
    |> Map.new(fn entry -> {entry["manifest"]["eval_role"], entry} end)
  end

  defp coverage(series_id, panel, experiments, checkpoints \\ %{}) do
    {train_ranges, dev_range, series_ancestry, source} = series_seed_info(series_id, experiments)

    baseline =
      if checkpoints["baseline"],
        do: collect_ancestor_training_ranges(checkpoints["baseline"], experiments),
        else: %{ranges: [], complete: true, missing: []}

    candidate =
      if checkpoints["candidate"],
        do: collect_ancestor_training_ranges(checkpoints["candidate"], experiments),
        else: %{ranges: [], complete: true, missing: []}

    start_seed = panel["start_seed"]
    count = panel["eval_runs"]

    finish =
      if is_integer(start_seed) and is_integer(count), do: start_seed + count - 1, else: nil

    panel_range =
      if safe_range?(start_seed, finish) and count > 0,
        do: %{"start" => start_seed, "end" => finish},
        else: nil

    overlaps =
      if panel_range do
        dev =
          if dev_range && overlap?(panel_range, dev_range),
            do: [
              %{
                "source" => "development",
                "start" => dev_range["start"],
                "end" => dev_range["end"]
              }
            ],
            else: []

        self =
          for range <- train_ranges,
              overlap?(panel_range, range),
              do: Map.merge(range, %{"source" => "self", "seriesId" => series_id})

        ancestor =
          for {name, ancestry} <- [
                {"series_ancestor", series_ancestry},
                {"baseline_ancestor", baseline},
                {"candidate_ancestor", candidate}
              ],
              range <- ancestry.ranges,
              overlap?(panel_range, range),
              do: Map.put(range, "source", name)

        dev ++ self ++ ancestor
      else
        []
      end

    complete = series_ancestry.complete and baseline.complete and candidate.complete

    status =
      cond do
        panel_range == nil -> "invalid"
        overlaps != [] -> "overlap"
        complete -> "disjoint"
        true -> "unknown"
      end

    %{
      status: status,
      panelRange: panel_range,
      devRange: dev_range,
      trainRanges: train_ranges,
      overlaps: overlaps,
      ancestryComplete: complete,
      series: series_ancestry,
      baseline: baseline,
      candidate: candidate,
      source: source
    }
  end

  defp issue(series_id, panel, experiments, checkpoints \\ %{}) do
    cond do
      not is_integer(panel["eval_runs"]) or panel["eval_runs"] < 1 or panel["eval_runs"] > 256 ->
        {"final-eval-runs", "Enter between 1 and 256 runs for the final panel."}

      not is_integer(panel["start_seed"]) or panel["start_seed"] < 0 or
          not safe_range?(panel["start_seed"], panel["start_seed"] + panel["eval_runs"] - 1) ->
        {"final-start-seed",
         "Enter a valid non-negative start seed so every final seed is in range."}

      not is_integer(panel["simulations"]) or panel["simulations"] < 1 or
          panel["simulations"] > 64 ->
        {"final-simulations", "Enter between 1 and 64 MCTS simulations."}

      not is_integer(panel["ascension"]) or panel["ascension"] < 0 or panel["ascension"] > 13 ->
        {"final-ascension", "Enter an Ascension level between 0 and 13."}

      panel["character"] != "all" and panel["character"] not in Protocol.campaign_characters() ->
        {"final-character", "Choose a valid character setting for the final panel."}

      true ->
        coverage = coverage(series_id, panel, experiments, checkpoints)

        if coverage.status == "overlap" do
          overlap = hd(coverage.overlaps)

          label =
            case overlap["source"] do
              "development" -> "development panel"
              "self" -> "series training range"
              "baseline_ancestor" -> "baseline checkpoint ancestor"
              "candidate_ancestor" -> "candidate checkpoint ancestor"
              _ -> "series ancestor"
            end

          message =
            case overlap["source"] do
              "development" ->
                "Final panel seeds must be disjoint from the development panel (#{overlap["start"]}–#{overlap["end"]})."

              "self" ->
                "Final panel seeds must be outside the series training range (#{overlap["start"]}–#{overlap["end"]})."

              _ ->
                "Final panel seeds overlap #{label} training seeds (#{overlap["start"]}–#{overlap["end"]} from #{overlap["seriesId"]})."
            end

          {"final-start-seed", message}
        else
          nil
        end
    end
  end

  defp suggest_start_seed(series_id, eval_runs, experiments) do
    candidate = 2_000_000

    coverage =
      coverage(
        series_id,
        %{"start_seed" => candidate, "eval_runs" => eval_runs},
        experiments
      )

    if coverage.status != "overlap",
      do: candidate,
      else:
        max(
          candidate,
          Enum.max([
            (coverage.devRange && coverage.devRange["end"]) || -1
            | Enum.map(coverage.trainRanges ++ coverage.series.ranges, & &1["end"])
          ])
        ) + 1
  end

  defp compatible_checkpoints(series_manifest, experiments, learned) do
    if is_nil(series_manifest) do
      []
    else
      width = series_manifest["width"]
      layers = series_manifest["layers"]
      heads = series_manifest["heads"]
      current = series_manifest["series_id"]

      initials =
        for run <- experiments,
            m = run["manifest"] || %{},
            m["phase"] == "train" and m["round"] == 1 and m["launch_mode"] == "fresh" and
              m["width"] == width and m["layers"] == layers and m["heads"] == heads do
          %{
            "digest" => m["model_revision"],
            "series" => m["series_id"],
            "round" => 0,
            "step" => 0,
            "strategicStep" => 0,
            "width" => width,
            "layers" => layers,
            "heads" => heads,
            "source" => "initial"
          }
        end

      (initials ++ learned)
      |> Enum.uniq_by(& &1["digest"])
      |> Enum.filter(&(&1["width"] == width and &1["layers"] == layers and &1["heads"] == heads))
      |> Enum.map(fn item ->
        series = item["series"]
        round = item["round"] || 0
        digest = item["digest"]

        label =
          if round == 0,
            do: "Initial fresh weights (#{String.slice(digest || "", 0, 8)})",
            else: "Round #{round} (#{String.slice(digest || "", 0, 8)})"

        Map.merge(item, %{
          "model_revision" => digest,
          "series_id" => series,
          "source" => item["source"] || "trained",
          "label" => label
        })
      end)
      |> Enum.sort_by(fn item ->
        {if(item["series_id"] == current, do: 0, else: 1), item["series_id"] || "",
         item["round"] || 0}
      end)
    end
  end

  defp prepare_manifests(series_manifest, panel, baseline, candidate, engine_version) do
    series_id = series_manifest["series_id"]

    shared =
      %{
        "round" => 1,
        "rounds" => 1,
        "workload" => "campaign_self_play",
        "chunk_size" => 1,
        "learning_rate" => series_manifest["learning_rate"],
        "strategic_replay_rounds" => series_manifest["strategic_replay_rounds"] || 1,
        "tactical_replay_rounds" => series_manifest["tactical_replay_rounds"] || 3
      }
      |> Map.merge(Map.take(series_manifest, ["label"]))

    Map.new([{"baseline", baseline}, {"candidate", candidate}], fn {role, checkpoint} ->
      {role,
       series_id
       |> expected_final_manifest(panel, checkpoint, role, engine_version)
       |> Map.merge(shared)
       |> Map.put("id", Protocol.final_eval_id(series_id, role))}
    end)
  end

  @final_fields ~w(series_id phase eval_panel eval_role model_revision start_seed eval_start_seed eval_runs chunk_count simulations character ascension width layers heads engine_version)

  defp manifest_matches?(existing, expected),
    do: Map.take(existing, @final_fields) === Map.take(expected, @final_fields)

  defp conflict(
         %{"comparison" => comparison, "panel" => panel} = record,
         baseline,
         candidate
       )
       when is_map(comparison) and is_map(panel) do
    bad =
      for {role, entry} <- [{"baseline", baseline}, {"candidate", candidate}],
          entry,
          manifest = entry["manifest"] || entry,
          expected =
            expected_final_manifest(
              record["series_id"],
              panel,
              comparison[role] || %{},
              role,
              manifest["engine_version"]
            ),
          not manifest_matches?(manifest, expected),
          do: role

    if bad != [],
      do: "Final #{Enum.join(bad, " and ")} manifest conflicts with the frozen final comparison."
  end

  defp conflict(_record, _baseline, _candidate), do: nil

  defp expected_final_manifest(series_id, panel, checkpoint, role, engine_version) do
    Map.merge(Map.take(panel, ~w(start_seed eval_runs simulations character ascension)), %{
      "series_id" => series_id,
      "phase" => "eval",
      "eval_panel" => "final",
      "eval_role" => role,
      "eval_start_seed" => panel["start_seed"],
      "chunk_count" => panel["eval_runs"],
      "engine_version" => engine_version
    })
    |> Map.merge(Map.take(checkpoint, ~w(model_revision width layers heads)))
  end

  defp plan_reconciliation(record, series_manifest, existing_by_role, engine_version) do
    comparison = record["comparison"]

    if not is_map(comparison) or not is_map(series_manifest) do
      %{status: "idle", conflicts: [], toPublish: [], error: nil}
    else
      expected =
        prepare_manifests(
          series_manifest,
          record["panel"],
          comparison["baseline"],
          comparison["candidate"],
          engine_version
        )

      conflicts =
        for role <- ["baseline", "candidate"],
            existing = existing_by_role[role],
            existing,
            not manifest_matches?(existing["manifest"] || existing, expected[role]),
            do: %{
              role: role,
              manifestId: expected[role]["id"],
              existing: existing,
              expected: expected[role]
            }

      if conflicts != [],
        do: %{
          status: "conflict",
          conflicts: conflicts,
          toPublish: [],
          error:
            "Final #{Enum.map_join(conflicts, " and ", & &1.role)} manifest conflicts with the frozen final comparison."
        },
        else:
          (
            to_publish =
              for role <- ["baseline", "candidate"],
                  is_nil(existing_by_role[role]),
                  do: %{role: role, manifest: expected[role]}

            %{
              status: if(to_publish == [], do: "synced", else: "publish"),
              conflicts: [],
              toPublish: to_publish,
              error: nil
            }
          )
    end
  end

  defp series_seed_info(series_id, experiments) do
    entries =
      experiments
      |> Enum.filter(
        &((&1["manifest"] || %{})["series_id"] == series_id and
            (&1["manifest"] || %{})["phase"] == "train")
      )
      |> Enum.sort_by(&get_in(&1, ["manifest", "round"]))

    latest = List.last(entries)

    source =
      case entries do
        [%{"manifest" => m} | _] -> m
        _ -> nil
      end

    if is_nil(latest) do
      {[], nil,
       %{
         ranges: [],
         complete: false,
         missing: [%{"kind" => "missing_series", "seriesId" => series_id}]
       }, nil}
    else
      m = latest["manifest"]
      start = m["start_seed"] - m["chunk_count"] * (m["round"] - 1)
      ending = start + m["chunk_count"] * m["rounds"] - 1
      full = if safe_range?(start, ending), do: [%{"start" => start, "end" => ending}], else: []

      own =
        Enum.flat_map(entries, fn e ->
          case training_range(e["manifest"]) do
            nil -> []
            range -> [range]
          end
        end)

      train = merge_ranges(full ++ own)
      dev_start = m["eval_start_seed"] || (source && source["eval_start_seed"])
      dev_runs = m["eval_runs"] || (source && source["eval_runs"]) || 0

      dev = seed_range(dev_start, dev_runs)

      ancestry =
        if source["launch_mode"] == "fresh",
          do: %{ranges: [], complete: true, missing: []},
          else: collect_ancestor_training_ranges(source["parent_model_revision"], experiments)

      {train, dev, ancestry, source}
    end
  end
end
