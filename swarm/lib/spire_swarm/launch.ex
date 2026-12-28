defmodule SpireSwarm.Launch do
  @moduledoc "Launch configuration and seed coverage rules owned by the control plane."

  alias SpireSwarm.Protocol

  @keys ~w(launchMode initSeed starting label character ascension rounds runsPerRound startSeed simulations learningRate width layers heads evalRuns evalStartSeed strategicReplayRounds tacticalReplayRounds)
  @max_safe 9_007_199_254_740_991

  def validate_cli_launch_config(raw) when is_map(raw) and not is_struct(raw) do
    issues =
      raw
      |> Map.keys()
      |> Enum.reject(&(&1 in @keys))
      |> Enum.sort()
      |> Enum.map(&issue(&1, "UNKNOWN_FIELD", "Unsupported launch config field '#{&1}'."))

    mode = raw["launchMode"]

    issues =
      if mode in ["fresh", "resume"],
        do: issues,
        else:
          issues ++
            [issue("launchMode", "INVALID_VALUE", "launchMode must be 'fresh' or 'resume'.")]

    fresh? = mode == "fresh"
    resume? = mode == "resume"

    issues =
      issues
      |> add_forbidden(
        raw,
        "starting",
        fresh?,
        "starting is only valid when launchMode is 'resume'."
      )
      |> add_forbidden(
        raw,
        "initSeed",
        resume?,
        "initSeed is only valid when launchMode is 'fresh'."
      )

    {init_seed, issues} = int_value(raw, "initSeed", issues, 0, @max_safe, nil, fresh?)
    {starting, issues} = starting_value(raw, issues, resume?)
    {label, issues} = label_value(raw, issues)

    {character, issues} =
      enum_value(raw, "character", issues, "all", ["all" | Protocol.campaign_characters()])

    {ascension, issues} = int_value(raw, "ascension", issues, 0, 13, 0, false)
    {rounds, issues} = int_value(raw, "rounds", issues, 1, Protocol.max_series_rounds(), 3, false)
    {runs, issues} = int_value(raw, "runsPerRound", issues, 1, Protocol.max_chunks(), 8, false)
    {seed, issues} = int_value(raw, "startSeed", issues, 0, @max_safe, 101, false)
    {simulations, issues} = int_value(raw, "simulations", issues, 1, 64, 4, false)
    {eval_runs, issues} = int_value(raw, "evalRuns", issues, 0, 256, 8, false)

    {eval_seed, issues} =
      int_value(
        raw,
        "evalStartSeed",
        issues,
        0,
        @max_safe,
        if(eval_runs == 0, do: 0, else: 1_000_000),
        false
      )

    {strategic, issues} = int_value(raw, "strategicReplayRounds", issues, 1, 1, 1, false)
    {tactical, issues} = int_value(raw, "tacticalReplayRounds", issues, 3, 3, 3, false)
    {learning_rate, issues} = float_value(raw, "learningRate", issues, 0.003)
    {width, issues} = int_value(raw, "width", issues, 8, 128, if(fresh?, do: 16), false, true)
    {layers, issues} = int_value(raw, "layers", issues, 1, 4, if(fresh?, do: 1), false)
    {heads, issues} = int_value(raw, "heads", issues, 1, 8, if(fresh?, do: 2), false)

    issues =
      if is_integer(width) and is_integer(heads) and rem(width, heads) != 0,
        do: issues ++ [issue("heads", "INVALID_VALUE", "heads must divide width evenly.")],
        else: issues

    if issues != [] do
      summary =
        if length(issues) == 1,
          do: hd(issues)["message"],
          else: "Launch config has #{length(issues)} validation errors: #{hd(issues)["message"]}"

      {:error,
       %{
         "code" => "INVALID_LAUNCH_CONFIG",
         "message" => summary,
         "details" => %{"issues" => issues}
       }}
    else
      normalized = %{
        "launchMode" => mode,
        "character" => character,
        "ascension" => ascension,
        "rounds" => rounds,
        "runsPerRound" => runs,
        "startSeed" => seed,
        "simulations" => simulations,
        "learningRate" => learning_rate,
        "evalRuns" => eval_runs,
        "evalStartSeed" => eval_seed,
        "strategicReplayRounds" => strategic,
        "tacticalReplayRounds" => tactical
      }

      normalized = maybe_put(normalized, "initSeed", if(fresh?, do: init_seed))
      normalized = maybe_put(normalized, "starting", if(resume?, do: starting))
      normalized = maybe_put(normalized, "label", label)
      normalized = maybe_put(normalized, "width", width)
      normalized = maybe_put(normalized, "layers", layers)
      normalized = maybe_put(normalized, "heads", heads)

      manifest = %{
        "launch_mode" => mode,
        "character" => character,
        "ascension" => ascension,
        "rounds" => rounds,
        "chunk_count" => runs,
        "start_seed" => seed,
        "simulations" => simulations,
        "learning_rate" => learning_rate,
        "eval_runs" => eval_runs,
        "eval_start_seed" => eval_seed,
        "strategic_replay_rounds" => strategic,
        "tactical_replay_rounds" => tactical
      }

      manifest = maybe_put(manifest, "init_seed", if(fresh?, do: init_seed))
      manifest = maybe_put(manifest, "starting", if(fresh?, do: "fresh", else: starting))

      manifest =
        maybe_put(
          manifest,
          "parent_model_revision",
          if(resume? and starting != "latest", do: starting)
        )

      manifest = maybe_put(manifest, "label", label)
      manifest = maybe_put(manifest, "width", width)
      manifest = maybe_put(manifest, "layers", layers)
      manifest = maybe_put(manifest, "heads", heads)
      {:ok, normalized, manifest}
    end
  end

  def validate_cli_launch_config(_),
    do:
      {:error,
       %{
         "code" => "INVALID_LAUNCH_CONFIG",
         "message" => "Launch config must be a JSON object.",
         "details" => %{
           "issues" => [issue("$", "INVALID_TYPE", "Launch config must be a JSON object.")]
         }
       }}

  def learned_models(experiments) do
    experiments
    |> Enum.flat_map(fn run ->
      m = run["manifest"] || %{}
      t = run["training"] || %{}

      if m["phase"] == "train" and is_binary(t["model_revision"]) do
        [
          %{
            "digest" => t["model_revision"],
            "step" => t["optimizer_steps"] || 0,
            "strategicStep" => t["strategic_optimizer_steps"] || 0,
            "series" => m["series_id"],
            "round" => m["round"],
            "width" => m["width"],
            "layers" => m["layers"],
            "heads" => m["heads"]
          }
        ]
      else
        []
      end
    end)
    |> Enum.uniq_by(& &1["digest"])
    |> Enum.sort_by(fn model -> {model["series"], model["round"]} end, :desc)
  end

  def resolve_launch_proposal(opts) do
    raw = opts["config"] || %{}
    experiments = opts["experiments"] || []

    {config, invalid} =
      if not Map.has_key?(raw, "launch_mode") and not Map.has_key?(raw, "start_seed") do
        case validate_cli_launch_config(raw) do
          {:ok, _normalized, manifest} -> {manifest, nil}
          {:error, error} -> {nil, error}
        end
      else
        {raw, nil}
      end

    if invalid do
      {:error, invalid}
    else
      do_resolve_launch(config, opts, experiments)
    end
  end

  def final_panel_coverage(series_id, panel, experiments, checkpoints \\ %{}) do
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

  def final_panel_issue(series_id, panel, experiments, checkpoints \\ %{}) do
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
        coverage = final_panel_coverage(series_id, panel, experiments, checkpoints)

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

  def suggested_final_start_seed(series_id, eval_runs, experiments) do
    candidate = 2_000_000

    coverage =
      final_panel_coverage(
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

  def compatible_final_checkpoints(series_manifest, experiments, learned \\ []) do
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

  def prepare_final_eval_manifests(series_manifest, panel, baseline, candidate, engine_version) do
    shared = %{
      "series_id" => series_manifest["series_id"],
      "round" => 1,
      "rounds" => 1,
      "phase" => "eval",
      "eval_panel" => "final",
      "workload" => "campaign_self_play",
      "chunk_size" => 1,
      "chunk_count" => panel["eval_runs"],
      "start_seed" => panel["start_seed"],
      "eval_start_seed" => panel["start_seed"],
      "eval_runs" => panel["eval_runs"],
      "simulations" => panel["simulations"],
      "character" => panel["character"],
      "ascension" => panel["ascension"],
      "learning_rate" => series_manifest["learning_rate"],
      "strategic_replay_rounds" => series_manifest["strategic_replay_rounds"] || 1,
      "tactical_replay_rounds" => series_manifest["tactical_replay_rounds"] || 3,
      "engine_version" => engine_version
    }

    shared = maybe_put(shared, "label", series_manifest["label"])

    Map.new([{"baseline", baseline}, {"candidate", candidate}], fn {role, cp} ->
      {role,
       shared
       |> Map.merge(Map.take(cp, ["width", "layers", "heads"]))
       |> Map.merge(%{
         "id" => Protocol.final_eval_id(series_manifest["series_id"], role),
         "eval_role" => role,
         "model_revision" => cp["model_revision"]
       })}
    end)
  end

  def final_manifest_matches?(existing, expected) do
    Enum.all?(
      ~w(series_id phase eval_panel eval_role model_revision start_seed eval_start_seed eval_runs chunk_count simulations character ascension width layers heads engine_version),
      &(existing[&1] === expected[&1])
    )
  end

  def final_panel_conflict(record, baseline_entry, candidate_entry) do
    comparison = record["comparison"]
    panel = record["panel"]

    if not is_map(comparison) or not is_map(panel) do
      nil
    else
      bad =
        for {role, entry} <- [{"baseline", baseline_entry}, {"candidate", candidate_entry}],
            entry do
          m = entry["manifest"] || entry
          expected = comparison[role] || %{}

          unless m["series_id"] == record["series_id"] and m["phase"] == "eval" and
                   m["eval_panel"] == "final" and m["eval_role"] == role and
                   m["model_revision"] == expected["model_revision"] and
                   m["start_seed"] == panel["start_seed"] and
                   m["eval_start_seed"] == panel["start_seed"] and
                   m["eval_runs"] == panel["eval_runs"] and m["chunk_count"] == panel["eval_runs"] and
                   m["simulations"] == panel["simulations"] and
                   m["character"] == panel["character"] and m["ascension"] == panel["ascension"] and
                   m["width"] == expected["width"] and m["layers"] == expected["layers"] and
                   m["heads"] == expected["heads"],
                 do: role
        end

      if bad == [],
        do: nil,
        else:
          "Final #{Enum.join(bad, " and ")} manifest conflicts with the frozen final comparison."
    end
  end

  def plan_final_reconciliation(record, series_manifest, existing_by_role, engine_version) do
    comparison = record["comparison"]

    if not is_map(comparison) or not is_map(series_manifest) do
      %{status: "idle", conflicts: [], toPublish: [], error: nil}
    else
      expected =
        prepare_final_eval_manifests(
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
            not final_manifest_matches?(existing["manifest"] || existing, expected[role]),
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

      dev =
        if dev_runs > 0 and safe_range?(dev_start, dev_start + dev_runs - 1),
          do: %{"start" => dev_start, "end" => dev_start + dev_runs - 1},
          else: nil

      ancestry =
        if source["launch_mode"] == "fresh",
          do: %{ranges: [], complete: true, missing: []},
          else: collect_ancestor_training_ranges(source["parent_model_revision"], experiments)

      {train, dev, ancestry, source}
    end
  end

  def prepare_extension(series_id, extra_rounds, reserved_panel, experiments, opts \\ %{}) do
    entries =
      Enum.filter(
        experiments,
        &((&1["manifest"] || %{})["series_id"] == series_id and
            (&1["manifest"] || %{})["phase"] == "train")
      )

    latest = Enum.max_by(entries, &get_in(&1, ["manifest", "round"]), fn -> nil end)

    cond do
      is_nil(latest) ->
        {:error,
         %{"code" => "SERIES_INCOMPLETE", "message" => "Series has no training manifest."}}

      latest["lifecycle"] && latest["lifecycle"]["status"] == "canceled" ->
        {:error,
         %{"code" => "SERIES_CANCELED", "message" => "Canceled series cannot be extended."}}

      latest["lifecycle"] && latest["lifecycle"]["status"] != "active" ->
        {:error, %{"code" => "SERIES_INCOMPLETE", "message" => "Series is not active."}}

      latest["result_count"] != latest["manifest"]["chunk_count"] or is_nil(latest["training"]) ->
        {:error,
         %{"code" => "SERIES_INCOMPLETE", "message" => "Latest round has not completed training."}}

      is_integer(opts["expectedBaseRound"]) and
          opts["expectedBaseRound"] != latest["manifest"]["round"] ->
        {:error,
         %{
           "code" => "SERIES_STATE_CHANGED",
           "message" => "Series changed while extension was being prepared."
         }}

      is_binary(opts["expectedModelRevision"]) and
          opts["expectedModelRevision"] != latest["training"]["model_revision"] ->
        {:error,
         %{
           "code" => "SERIES_STATE_CHANGED",
           "message" => "Latest trained checkpoint changed while extension was being prepared."
         }}

      is_binary(opts["expectedNextManifestId"]) and
          opts["expectedNextManifestId"] !=
            Protocol.round_id(series_id, latest["manifest"]["round"] + 1) ->
        {:error,
         %{
           "code" => "SERIES_STATE_CHANGED",
           "message" => "Next manifest id changed while extension was being prepared."
         }}

      not is_integer(extra_rounds) or extra_rounds < 1 ->
        {:error,
         %{"code" => "INVALID_EXTENSION", "message" => "Enter a positive whole number of rounds."}}

      latest["manifest"]["round"] + extra_rounds > Protocol.max_series_rounds() ->
        {:error,
         %{
           "code" => "INVALID_EXTENSION",
           "message" => "A series can have at most #{Protocol.max_series_rounds()} rounds."
         }}

      true ->
        m = latest["manifest"]
        round = m["round"] + 1

        next =
          m
          |> Map.drop(["type", "protocol_version", "room", "signature", "created_at"])
          |> Map.merge(%{
            "id" => Protocol.round_id(series_id, round),
            "round" => round,
            "rounds" => m["round"] + extra_rounds,
            "start_seed" => m["start_seed"] + m["chunk_count"],
            "model_revision" => latest["training"]["model_revision"]
          })

        first = next["start_seed"] - next["chunk_count"] * (round - 1)
        last = first + next["chunk_count"] * next["rounds"] - 1

        reserved =
          if is_map(reserved_panel), do: reserved_panel["panel"] || reserved_panel, else: nil

        reserved_overlap =
          reserved && is_integer(reserved["start_seed"]) && is_integer(reserved["eval_runs"]) &&
            reserved["eval_runs"] > 0 &&
            first <= reserved["start_seed"] + reserved["eval_runs"] - 1 &&
            last >= reserved["start_seed"]

        final_overlap =
          Enum.any?(experiments, fn run ->
            p = run["manifest"] || %{}
            start = p["eval_start_seed"] || p["start_seed"]
            count = p["eval_runs"] || p["chunk_count"]

            p["series_id"] == series_id and p["phase"] == "eval" and p["eval_panel"] == "final" and
              is_integer(start) and is_integer(count) and count > 0 and first <= start + count - 1 and
              last >= start
          end)

        cond do
          reserved_overlap == true or final_overlap ->
            {:error,
             %{
               "code" => "FINAL_PANEL_OVERLAP",
               "message" =>
                 "Extended training seeds (#{first}–#{last}) would overlap a protected final panel."
             }}

          launch_issue(next, experiments) ->
            {field, message} = launch_issue(next, experiments)
            {:error, %{"code" => "INVALID_EXTENSION", "field" => field, "message" => message}}

          true ->
            body =
              Map.merge(next, %{
                "room" => opts["room"] || m["room"],
                "signature" => String.duplicate("0", 128),
                "created_at" => opts["nowMs"] || System.system_time(:millisecond)
              })

            case Protocol.wire_message("manifest", body) do
              {:ok, _} ->
                {:ok, next}

              {:error, _} ->
                {:error,
                 %{
                   "code" => "INVALID_EXTENSION",
                   "message" =>
                     "The extended training seeds must stay in range and disjoint from the evaluation seeds."
                 }}
            end
        end
    end
  end

  def build_launch_preview(opts) do
    opts = Map.put(opts, "strictResumeArchitecture", true)

    case resolve_launch_proposal(opts) do
      {:error, error} ->
        {:error, error}

      {:ok, p} ->
        s = p.settings
        a = p.architecture
        provenance = p.provenance
        rounds = p.rounds

        limit =
          case opts["scheduleLimit"] do
            n when is_integer(n) and n > 0 -> min(n, 50)
            _ -> 20
          end

        summarized = rounds > limit
        head = if summarized, do: div(limit + 1, 2), else: rounds
        tail = if summarized, do: div(limit, 2), else: 0

        chosen =
          Enum.to_list(1..head) ++
            if(tail > 0, do: Enum.to_list((rounds - tail + 1)..rounds), else: [])

        schedule =
          Enum.map(chosen, fn round ->
            train_start = s["start_seed"] + s["chunk_count"] * (round - 1)
            eval_runs = s["eval_runs"] || 0

            %{
              "round" => round,
              "train" => %{
                "startSeed" => train_start,
                "endSeed" => train_start + s["chunk_count"] - 1,
                "runs" => s["chunk_count"]
              },
              "eval" =>
                if(eval_runs > 0,
                  do: %{
                    "startSeed" => s["eval_start_seed"],
                    "endSeed" => s["eval_start_seed"] + eval_runs - 1,
                    "runs" => eval_runs
                  },
                  else: nil
                )
            }
          end)

        omitted_start = head + 1
        omitted_end = rounds - tail
        coverage = p.seedCoverage
        warnings = []

        warnings =
          if coverage.status == "unknown" or not coverage.ancestryComplete,
            do: [
              %{
                "code" => "INCOMPLETE_ANCESTRY",
                "message" =>
                  "Checkpoint lineage is incomplete in the current replica; only known ancestor training ranges could be checked for overlap."
              }
              | warnings
            ],
            else: warnings

        warnings =
          if p.launchMode == "resume",
            do: [
              %{
                "code" => "CHECKPOINT_BYTES_NOT_VERIFIED",
                "message" =>
                  "Preview resolves checkpoint metadata only and does not fetch or verify checkpoint bytes; launch must verify availability before publishing."
              }
              | warnings
            ],
            else: warnings

        warnings =
          if get_in(opts, ["observation", "replicaState"]) in [
               "cached_offline",
               "cached",
               "offline",
               "unavailable"
             ],
             do: [
               %{
                 "code" => "OFFLINE_CACHED_OBSERVATION",
                 "message" =>
                   "Preview uses the last cached replica observation because the room is offline."
               }
               | warnings
             ],
             else: warnings

        resolved = %{
          "character" => s["character"],
          "ascension" => s["ascension"],
          "label" => s["label"],
          "launchMode" => provenance["launch_mode"],
          "optimizerState" => provenance["optimizer_state"],
          "initSeed" => provenance["init_seed"],
          "parentModelRevision" => provenance["parent_model_revision"],
          "architecture" => a,
          "learningRate" => s["learning_rate"],
          "simulations" => s["simulations"],
          "runsPerRound" => s["chunk_count"],
          "chunkSize" => s["chunk_size"],
          "rounds" => rounds,
          "replay" => %{
            "strategicReplayRounds" => s["strategic_replay_rounds"],
            "tacticalReplayRounds" => s["tactical_replay_rounds"]
          },
          "evaluation" => %{
            "enabled" => (s["eval_runs"] || 0) > 0,
            "evalRuns" => s["eval_runs"],
            "evalStartSeed" => if(s["eval_runs"] > 0, do: s["eval_start_seed"]),
            "reuseSchedule" =>
              if(s["eval_runs"] > 0, do: "same_seeds_each_round", else: "disabled")
          }
        }

        checkpoint =
          if p.launchMode == "fresh",
            do: %{
              "mode" => "fresh",
              "source" => p.checkpointSource,
              "initSeed" => provenance["init_seed"],
              "revision" => nil,
              "bytesVerifiedAvailable" => false
            },
            else: %{
              "mode" => "resume",
              "requested" => p.requestedStarting,
              "source" => p.checkpointSource,
              "revision" => p.target["digest"],
              "seriesId" => p.target["series"],
              "round" => p.target["round"],
              "step" => p.target["step"],
              "strategicStep" => p.target["strategicStep"],
              "architecture" => Map.take(p.target, ["width", "layers", "heads"]),
              "bytesVerifiedAvailable" => false
            }

        {:ok,
         %{
           "valid" => true,
           "published" => false,
           "publishAuthorized" => false,
           "revalidationRequired" => true,
           "seriesId" => nil,
           "modelRevision" => nil,
           "resolved" => resolved,
           "checkpoint" => checkpoint,
           "workload" => %{
             "trainingRuns" => p.workload["training"],
             "heldOutRuns" => p.workload["heldOut"],
             "totalRuns" => p.workload["total"],
             "simulationsPerDecision" => s["simulations"],
             "rounds" => rounds,
             "runsPerRound" => s["chunk_count"],
             "evalRunsPerRound" => s["eval_runs"]
           },
           "schedule" => %{
             "trainingRange" => %{
               "start" => s["start_seed"],
               "end" => s["start_seed"] + s["chunk_count"] * rounds - 1
             },
             "heldOutRange" =>
               if(s["eval_runs"] > 0,
                 do: %{
                   "start" => s["eval_start_seed"],
                   "end" => s["eval_start_seed"] + s["eval_runs"] - 1
                 }
               ),
             "heldOutReuse" =>
               if(s["eval_runs"] > 0, do: "same_seeds_each_round", else: "disabled"),
             "roundsTotal" => rounds,
             "returned" => length(schedule),
             "summarized" => summarized,
             "omittedRounds" =>
               if(summarized, do: max(0, omitted_end - omitted_start + 1), else: 0),
             "omittedRange" =>
               if(summarized and omitted_end >= omitted_start,
                 do: %{"startRound" => omitted_start, "endRound" => omitted_end}
               ),
             "rounds" => schedule
           },
           "seedCoverage" => coverage,
           "warnings" => Enum.reverse(warnings)
         }}
    end
  end

  defp do_resolve_launch(config, opts, experiments) do
    mode = config["launch_mode"] || if(config["starting"] == "fresh", do: "fresh", else: "resume")

    settings =
      Map.merge(
        %{
          "ascension" => 0,
          "learning_rate" => 0.003,
          "eval_runs" => 8,
          "eval_start_seed" => 1_000_000,
          "character" => "all",
          "strategic_replay_rounds" => 1,
          "tactical_replay_rounds" => 3,
          "workload" => "campaign_self_play",
          "chunk_size" => 1
        },
        config
      )
      |> Map.delete("starting")

    settings =
      if is_binary(settings["label"]),
        do: Map.update!(settings, "label", &String.trim/1),
        else: settings

    revisions = opts["revisions"] || learned_models(experiments)

    target =
      cond do
        mode == "fresh" ->
          nil

        config["starting"] == "latest" ->
          List.first(revisions)

        true ->
          Enum.find(
            revisions,
            &(&1["digest"] == (config["parent_model_revision"] || config["starting"]))
          )
      end

    architecture =
      if mode == "fresh" do
        %{
          "width" => config["width"] || 16,
          "heads" => config["heads"] || 2,
          "layers" => config["layers"] || 1
        }
      else
        if target, do: Map.take(target, ["width", "heads", "layers"]), else: %{}
      end

    cond do
      mode not in ["fresh", "resume"] ->
        {:error,
         launch_error(
           "launch-mode",
           "Choose either fresh weights or a checkpoint to resume.",
           nil
         )}

      mode == "resume" and opts["requireConcreteCheckpoint"] == true and
          config["starting"] == "latest" ->
        {:error,
         launch_error(
           "starting",
           "Resumed launch requires a concrete 64-hex checkpoint revision; 'latest' is only allowed in preview.",
           "CONCRETE_CHECKPOINT_REQUIRED"
         )}

      mode == "resume" and is_nil(target) ->
        {:error, launch_error("starting", "Choose a learned revision.", "CHECKPOINT_UNAVAILABLE")}

      mode == "resume" and opts["strictResumeArchitecture"] == true and
          Enum.any?(
            ["width", "layers", "heads"],
            &(config[&1] != nil and config[&1] != target[&1])
          ) ->
        {:error,
         launch_error(
           "architecture",
           "Resumed launch architecture must match the checkpoint.",
           "ARCHITECTURE_MISMATCH"
         )}

      true ->
        provenance =
          if mode == "fresh",
            do: %{
              "launch_mode" => "fresh",
              "optimizer_state" => "fresh",
              "init_seed" => config["init_seed"]
            },
            else: %{
              "launch_mode" => "resume",
              "optimizer_state" => "restored",
              "parent_model_revision" => target["digest"]
            }

        resolved = Map.merge(Map.merge(settings, architecture), provenance)

        case launch_issue(resolved, experiments) do
          nil ->
            rounds = settings["rounds"]

            workload = %{
              "training" => rounds * settings["chunk_count"],
              "heldOut" => rounds * settings["eval_runs"],
              "total" => rounds * (settings["chunk_count"] + settings["eval_runs"])
            }

            coverage = held_out_seed_coverage(resolved, experiments)

            {:ok,
             %{
               launchMode: mode,
               rounds: rounds,
               settings: settings,
               architecture: architecture,
               provenance: provenance,
               target: target,
               checkpointSource:
                 if(mode == "fresh",
                   do: "fresh",
                   else: if(config["starting"] == "latest", do: "latest", else: "explicit")
                 ),
               requestedStarting: config["starting"],
               workload: workload,
               seedCoverage: coverage
             }}

          {field, message} ->
            {:error, launch_error(field, message, nil)}
        end
    end
  end

  defp launch_error(field, message, code),
    do: %{"field" => field, "message" => message, "code" => code}

  def collect_ancestor_training_ranges(parent_revision, experiments) when is_list(experiments) do
    if parent_revision in [nil, ""] do
      %{ranges: [], complete: true, missing: []}
    else
      producers =
        Enum.reduce(experiments, %{}, fn run, acc ->
          m = run["manifest"] || %{}
          produced = get_in(run, ["training", "model_revision"])

          if m["phase"] == "train" and is_binary(produced),
            do: Map.put_new(acc, produced, run),
            else: acc
        end)

      fresh =
        for run <- experiments,
            m = run["manifest"] || %{},
            m["phase"] == "train" and m["round"] == 1 and m["launch_mode"] == "fresh" and
              is_binary(m["model_revision"]),
            into: MapSet.new(),
            do: m["model_revision"]

      walk_ancestors(parent_revision, producers, fresh, MapSet.new(), %{}, [], true)
    end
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

  def held_out_seed_coverage(config, experiments \\ []) do
    round = config["round"] || 1
    own_start = config["start_seed"] - config["chunk_count"] * (round - 1)
    own_end = own_start + config["chunk_count"] * config["rounds"] - 1

    own =
      if safe_range?(own_start, own_end), do: %{"start" => own_start, "end" => own_end}, else: nil

    ancestry =
      if config["launch_mode"] == "resume" or config["parent_model_revision"],
        do: collect_ancestor_training_ranges(config["parent_model_revision"], experiments),
        else: %{
          ranges: [],
          complete: config["launch_mode"] == "fresh",
          missing:
            if(config["launch_mode"] == "fresh", do: [], else: [%{"kind" => "historical_launch"}])
        }

    eval_runs = config["eval_runs"] || 0
    eval_start = config["eval_start_seed"]
    eval_end = eval_start + eval_runs - 1

    eval =
      if eval_runs > 0 and safe_range?(eval_start, eval_end),
        do: %{"start" => eval_start, "end" => eval_end},
        else: nil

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

      config["eval_runs"] > 0 and
          not safe_range?(
            config["eval_start_seed"],
            config["eval_start_seed"] + config["eval_runs"] - 1
          ) ->
        {"eval-start-seed",
         "Lower the evaluation start seed or run count so every seed is in range."}

      config["eval_runs"] > 0 and
          held_out_seed_coverage(Map.put_new(config, "launch_mode", "fresh"), experiments).status ==
            "overlap" ->
        eval_overlap_issue(config, experiments)

      true ->
        nil
    end
  end

  defp eval_overlap_issue(config, experiments) do
    overlap = held_out_seed_coverage(config, experiments).overlaps |> hd()

    if overlap["source"] == "self",
      do:
        {"eval-start-seed",
         "Evaluation seeds must be outside the training range (#{overlap["start"]}–#{overlap["end"]})."},
      else:
        {"eval-start-seed",
         "Evaluation seeds overlap ancestor training seeds (#{overlap["start"]}–#{overlap["end"]} from #{overlap["seriesId"]})."}
  end

  defp training_range(m) do
    start = m["start_seed"]
    count = m["chunk_count"]
    end_seed = start + count - 1
    if safe_range?(start, end_seed), do: %{"start" => start, "end" => end_seed}, else: nil
  end

  defp safe_range?(start, ending),
    do:
      is_integer(start) and start >= 0 and start <= 9_007_199_254_740_991 and is_integer(ending) and
        ending >= start and ending <= 9_007_199_254_740_991

  defp overlap?(a, b), do: a["start"] <= b["end"] and a["end"] >= b["start"]

  defp merge_ranges(ranges) do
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

  defp issue(field, code, message), do: %{"field" => field, "code" => code, "message" => message}
  defp maybe_put(map, _key, nil), do: map
  defp maybe_put(map, key, value), do: Map.put(map, key, value)

  defp add_forbidden(issues, raw, key, forbidden?, message),
    do:
      if(forbidden? and Map.has_key?(raw, key),
        do: issues ++ [issue(key, "FORBIDDEN_FIELD", message)],
        else: issues
      )

  defp int_value(raw, key, issues, min, max, fallback, required, even \\ false) do
    case Map.fetch(raw, key) do
      :error when is_integer(fallback) ->
        {fallback, issues}

      :error when required ->
        {nil, issues ++ [issue(key, "REQUIRED", "#{key} is required.")]}

      :error ->
        {fallback, issues}

      {:ok, value}
      when is_integer(value) and value >= min and value <= max and
             (not even or rem(value, 2) == 0) ->
        {value, issues}

      {:ok, _} ->
        {nil,
         issues ++
           [issue(key, "INVALID_RANGE", "#{key} must be an integer between #{min} and #{max}.")]}
    end
  end

  defp enum_value(raw, key, issues, fallback, allowed) do
    value = Map.get(raw, key, fallback)

    if value in allowed,
      do: {value, issues},
      else: {fallback, issues ++ [issue(key, "INVALID_VALUE", "#{key} is invalid.")]}
  end

  defp label_value(raw, issues) do
    case raw["label"] do
      nil ->
        {nil, issues}

      value when is_binary(value) ->
        trimmed = String.trim(value)

        cond do
          String.length(trimmed) > 48 ->
            {nil,
             issues ++ [issue("label", "INVALID_RANGE", "label must be at most 48 characters.")]}

          trimmed == "" ->
            {nil, issues}

          true ->
            {trimmed, issues}
        end

      _ ->
        {nil, issues ++ [issue("label", "INVALID_TYPE", "label must be a string.")]}
    end
  end

  defp starting_value(raw, issues, required) do
    case raw["starting"] do
      nil when not required ->
        {nil, issues}

      value when is_binary(value) ->
        value = String.trim(value)

        if value == "latest" or Regex.match?(~r/\A[0-9a-f]{64}\z/, value),
          do: {value, issues},
          else:
            {nil,
             issues ++
               [
                 issue(
                   "starting",
                   "INVALID_VALUE",
                   "starting must be 'latest' or a 64-character lowercase hex checkpoint revision."
                 )
               ]}

      _ ->
        {nil,
         issues ++
           [
             issue(
               "starting",
               "REQUIRED",
               "starting must be 'latest' or a 64-character lowercase hex checkpoint revision."
             )
           ]}
    end
  end

  defp float_value(raw, key, issues, fallback) do
    case raw[key] do
      nil ->
        {fallback, issues}

      value when is_number(value) and value >= 0.00001 and value <= 0.1 ->
        {value * 1.0, issues}

      _ ->
        {fallback,
         issues ++
           [
             issue(
               key,
               "INVALID_RANGE",
               "learningRate must be a finite number between 0.00001 and 0.1."
             )
           ]}
    end
  end
end
