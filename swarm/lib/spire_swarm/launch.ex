defmodule SpireSwarm.Launch do
  @moduledoc "Launch configuration and seed coverage rules owned by the control plane."

  alias SpireSwarm.Protocol
  alias SpireSwarm.Launch.{FinalPanel, Seeds}
  import Seeds, only: [seed_range: 2, overlap?: 2]

  @max_safe 9_007_199_254_740_991

  def validate_cli_launch_config(raw) when is_map(raw) and not is_struct(raw) do
    mode = raw["launchMode"]

    fresh? = mode == "fresh"
    resume? = mode == "resume"

    fields = [
      {"initSeed", "init_seed", {:int, 0, @max_safe, nil, fresh?, false}},
      {"starting", "starting", :starting},
      {"label", "label", :label},
      {"character", "character", :character},
      {"ascension", "ascension", {:int, 0, 13, 0}},
      {"rounds", "rounds", {:int, 1, Protocol.max_series_rounds(), 3}},
      {"runsPerRound", "chunk_count", {:int, 1, Protocol.max_chunks(), 8}},
      {"startSeed", "start_seed", {:int, 0, @max_safe, 101}},
      {"simulations", "simulations", {:int, 1, 64, 4}},
      {"evalRuns", "eval_runs", {:int, 0, 256, 8}},
      {"evalStartSeed", "eval_start_seed",
       {:int, 0, @max_safe, if(raw["evalRuns"] == 0, do: 0, else: 1_000_000)}},
      {"strategicReplayRounds", "strategic_replay_rounds", {:int, 1, 1, 1}},
      {"tacticalReplayRounds", "tactical_replay_rounds", {:int, 3, 3, 3}},
      {"learningRate", "learning_rate", :learning_rate},
      {"width", "width", {:int, 8, 128, if(fresh?, do: 16), false, true}},
      {"layers", "layers", {:int, 1, 4, if(fresh?, do: 1)}},
      {"heads", "heads", {:int, 1, 8, if(fresh?, do: 2)}}
    ]

    allowed = ["launchMode" | Enum.map(fields, &elem(&1, 0))]

    issues =
      raw
      |> Map.keys()
      |> Enum.reject(&(&1 in allowed))
      |> Enum.sort()
      |> Enum.map(&issue(&1, "UNKNOWN_FIELD", "Unsupported launch config field '#{&1}'."))

    issues =
      if fresh? or resume?,
        do: issues,
        else:
          issues ++
            [issue("launchMode", "INVALID_VALUE", "launchMode must be 'fresh' or 'resume'.")]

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

    {normalized, manifest, issues} =
      Enum.reduce(fields, {%{"launchMode" => mode}, %{"launch_mode" => mode}, issues}, fn {key,
                                                                                           dest,
                                                                                           spec},
                                                                                          {normalized,
                                                                                           manifest,
                                                                                           issues} ->
        {value, issues} =
          case spec do
            {:int, min, max, default} ->
              int_value(raw, key, issues, min, max, default, false)

            {:int, min, max, default, required, even} ->
              int_value(raw, key, issues, min, max, default, required, even)

            :starting ->
              starting_value(raw, issues, resume?)

            :label ->
              label_value(raw, issues)

            :character ->
              enum_value(raw, key, issues, "all", ["all" | Protocol.campaign_characters()])

            :learning_rate ->
              float_value(raw, key, issues, 0.003)
          end

        {maybe_put(normalized, key, value), maybe_put(manifest, dest, value), issues}
      end)

    width = normalized["width"]
    heads = normalized["heads"]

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
      manifest =
        if fresh?,
          do: Map.put(manifest, "starting", "fresh"),
          else:
            maybe_put(
              manifest,
              "parent_model_revision",
              if(normalized["starting"] != "latest", do: normalized["starting"])
            )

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

    if is_map(raw) and opts["configFormat"] != "cli" and
         not Map.has_key?(raw, "launchMode") and
         (Map.has_key?(raw, "launch_mode") or Map.has_key?(raw, "starting")) do
      do_resolve_launch(raw, opts, experiments)
    else
      with {:ok, _normalized, manifest} <- validate_cli_launch_config(raw) do
        do_resolve_launch(manifest, opts, experiments)
      end
    end
  end

  defdelegate inspect_final_panel(series, opts, runs), to: FinalPanel, as: :inspect_panel

  defdelegate validate_final_panel_reservation(series, panel, runs),
    to: FinalPanel,
    as: :validate_reservation

  defdelegate prepare_final_comparison(series, panel, baseline, candidate, engine, runs),
    to: FinalPanel,
    as: :prepare_comparison

  defdelegate plan_final_reconciliation(record, runs, engine),
    to: FinalPanel,
    as: :plan_reconciliation

  defdelegate plan_final_reconciliation(record, series, entries, engine),
    to: FinalPanel,
    as: :plan_reconciliation

  defdelegate final_panel_conflicts(panels, runs), to: FinalPanel, as: :conflicts
  defdelegate final_panel_conflict(record, baseline, candidate), to: FinalPanel, as: :conflict

  defdelegate final_panel_coverage(series, panel, runs, checkpoints \\ %{}),
    to: FinalPanel,
    as: :coverage

  defdelegate final_panel_issue(series, panel, runs, checkpoints \\ %{}),
    to: FinalPanel,
    as: :issue

  defdelegate suggested_final_start_seed(series, count, runs),
    to: FinalPanel,
    as: :suggest_start_seed

  defdelegate compatible_final_checkpoints(series, runs, learned \\ []),
    to: FinalPanel,
    as: :compatible_checkpoints

  defdelegate prepare_final_eval_manifests(series, panel, baseline, candidate, engine),
    to: FinalPanel,
    as: :prepare_manifests

  defdelegate final_manifest_matches?(existing, expected), to: FinalPanel, as: :manifest_matches?

  def prepare_extension(series_id, extra_rounds, reserved_panel, experiments, opts \\ %{}) do
    series = Enum.filter(experiments, &(&1["manifest"]["series_id"] == series_id))
    {final, entries} = Enum.split_with(series, &(&1["manifest"]["eval_panel"] == "final"))

    training =
      entries
      |> Enum.filter(&(&1["manifest"]["phase"] == "train"))
      |> Enum.sort_by(& &1["manifest"]["round"])

    latest = List.last(training)

    evaluated =
      for entry <- entries,
          entry["manifest"]["phase"] == "eval",
          into: MapSet.new(),
          do: entry["manifest"]["round"]

    cond do
      Enum.any?(entries, &(get_in(&1, ["lifecycle", "status"]) == "canceled")) ->
        {:error, %{"code" => "SERIES_CANCELED", "message" => "This series was canceled."}}

      Enum.any?(entries, &((&1["reissue_count"] || 0) > 0 or (&1["reissue_chunks"] || []) != [])) ->
        {:error,
         %{
           "code" => "SERIES_REISSUING",
           "message" => "Wait for reissued chunks in this series to finish."
         }}

      is_nil(latest) or length(training) != latest["manifest"]["rounds"] or
        Enum.any?(entries, &(&1["result_count"] != &1["manifest"]["chunk_count"])) or
          Enum.any?(Enum.with_index(training, 1), fn {entry, round} ->
            m = entry["manifest"]

            m["round"] != round or is_nil(entry["training"]) or
                (m["eval_runs"] > 0 and not MapSet.member?(evaluated, round))
          end) ->
        {:error,
         %{
           "code" => "SERIES_INCOMPLETE",
           "message" => "Wait for this series to finish training and evaluation."
         }}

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

        panels = [
          {"reserved final panel",
           reserved && seed_range(reserved["start_seed"], reserved["eval_runs"])}
          | Enum.map(final, fn %{"manifest" => m} ->
              {"published final panel (#{m["eval_role"]})",
               seed_range(m["eval_start_seed"], m["eval_runs"])}
            end)
        ]

        cond do
          protected =
              Enum.find(panels, fn {_, range} ->
                range && overlap?(%{"start" => first, "end" => last}, range)
              end) ->
            {label, range} = protected

            {:error,
             %{
               "code" => "FINAL_PANEL_OVERLAP",
               "message" =>
                 "Extended training seeds (#{first}–#{last}) would overlap the #{label} (#{range["start"]}–#{range["end"]})."
             }}

          problem = launch_issue(next, experiments) ->
            {field, message} = problem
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
          case opts["observation"] do
            %{} = observation ->
              cond do
                observation["replicaState"] == "cached_offline" or
                    observation["connectionState"] in ["disconnected", "connecting"] ->
                  [
                    %{
                      "code" => "OFFLINE_CACHED_OBSERVATION",
                      "message" =>
                        "Preview was resolved against a disconnected or cached offline replica; revalidate against a synced swarm before launching."
                    }
                    | warnings
                  ]

                observation["connectionState"] != "synced" or observation["applyingSync"] == true ->
                  [
                    %{
                      "code" => "PARTIAL_OBSERVATION",
                      "message" =>
                        "Replica observation may be partial or still syncing; revalidate against current swarm state before launching."
                    }
                    | warnings
                  ]

                true ->
                  warnings
              end

            _ ->
              warnings
          end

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

    mismatch =
      if (mode == "resume" and target) && opts["strictResumeArchitecture"] == true,
        do: Enum.find(~w(width layers heads), &(config[&1] != nil and config[&1] != target[&1]))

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

      mismatch ->
        {:error,
         launch_error(
           mismatch,
           "Resumed launch #{mismatch} must match the checkpoint (#{target[mismatch]}).",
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

  defdelegate collect_ancestor_training_ranges(parent_revision, runs), to: Seeds
  defdelegate series_held_out_coverage(runs), to: Seeds
  defdelegate held_out_seed_coverage(config, runs \\ []), to: Seeds
  defdelegate launch_issue(config, runs \\ []), to: Seeds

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
