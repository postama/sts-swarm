defmodule SpireSwarm.LaunchTest do
  use ExUnit.Case, async: true

  alias SpireSwarm.Launch

  test "validates and normalizes fresh CLI configuration for manifests" do
    assert {:ok, normalized, manifest} =
             Launch.validate_cli_launch_config(%{
               "launchMode" => "fresh",
               "initSeed" => 17,
               "rounds" => 4,
               "runsPerRound" => 9,
               "label" => "  smoke  "
             })

    assert normalized["label"] == "smoke"
    assert normalized["width"] == 16
    assert manifest["launch_mode"] == "fresh"
    assert manifest["init_seed"] == 17
    assert manifest["chunk_count"] == 9
    refute Map.has_key?(manifest, "parent_model_revision")
  end

  test "validates resumed config and preserves absent architecture keys" do
    digest = String.duplicate("a", 64)

    assert {:ok, normalized, manifest} =
             Launch.validate_cli_launch_config(%{"launchMode" => "resume", "starting" => digest})

    assert normalized["starting"] == digest
    refute Map.has_key?(normalized, "width")
    assert manifest["parent_model_revision"] == digest
    refute Map.has_key?(manifest, "width")
  end

  test "returns ordered validation issues for unknown and incompatible fields" do
    assert {:error, %{"code" => "INVALID_LAUNCH_CONFIG", "details" => %{"issues" => issues}}} =
             Launch.validate_cli_launch_config(%{
               "launchMode" => "fresh",
               "initSeed" => 0,
               "width" => 16,
               "heads" => 3,
               "z" => true,
               "a" => true
             })

    assert Enum.map(issues, & &1["field"]) == ["a", "z", "heads"]
  end

  test "rejects fixed-value fields in CLI launch configuration" do
    for field <- ["strategicReplayRounds", "tacticalReplayRounds", "workload", "chunkSize"] do
      assert {:error,
              %{"details" => %{"issues" => [%{"field" => ^field, "code" => "UNKNOWN_FIELD"}]}}} =
               Launch.validate_cli_launch_config(%{
                 "launchMode" => "fresh",
                 "initSeed" => 1,
                 field => 1
               })
    end
  end

  test "computes held-out seed coverage against training ranges and checkpoint ancestry" do
    config = %{
      "launch_mode" => "fresh",
      "init_seed" => 0,
      "start_seed" => 100,
      "chunk_count" => 10,
      "rounds" => 2,
      "round" => 1,
      "eval_runs" => 4,
      "eval_start_seed" => 1_000
    }

    assert Launch.held_out_seed_coverage(config).status == "disjoint"
    assert Launch.held_out_seed_coverage(%{config | "eval_start_seed" => 105}).status == "overlap"

    parent = String.duplicate("a", 64)

    runs = [
      %{
        "manifest" => %{
          "phase" => "train",
          "series_id" => "old",
          "round" => 1,
          "start_seed" => 500,
          "chunk_count" => 10,
          "model_revision" => parent,
          "launch_mode" => "fresh"
        },
        "training" => %{"model_revision" => String.duplicate("b", 64)}
      }
    ]

    ancestry =
      SpireSwarm.Launch.Seeds.collect_ancestor_training_ranges(String.duplicate("b", 64), runs)

    assert ancestry.complete
    assert [%{"seriesId" => "old", "start" => 500, "end" => 509}] = ancestry.ranges
  end

  test "resolves fresh and resumed launch proposals using concrete learned checkpoints" do
    fixed_settings = %{
      "workload" => "campaign_self_play",
      "chunk_size" => 1,
      "strategic_replay_rounds" => 1,
      "tactical_replay_rounds" => 3
    }

    fresh = %{
      "launchMode" => "fresh",
      "initSeed" => 8,
      "rounds" => 2,
      "runsPerRound" => 4,
      "evalRuns" => 0
    }

    assert {:ok, proposal} = Launch.resolve_launch_proposal(%{"config" => fresh})
    assert proposal.launchMode == "fresh"
    assert proposal.workload["training"] == 8

    assert Map.take(proposal.settings, Map.keys(fixed_settings)) == fixed_settings

    assert proposal.provenance == %{
             "launch_mode" => "fresh",
             "optimizer_state" => "fresh",
             "init_seed" => 8
           }

    assert {:ok, overridden} =
             Launch.resolve_launch_proposal(%{
               "config" => %{
                 "launch_mode" => "fresh",
                 "init_seed" => 9,
                 "rounds" => 1,
                 "chunk_count" => 1,
                 "start_seed" => 101,
                 "workload" => "alternate",
                 "chunk_size" => 9,
                 "strategic_replay_rounds" => 8,
                 "tactical_replay_rounds" => 8
               }
             })

    assert Map.take(overridden.settings, Map.keys(fixed_settings)) == fixed_settings

    train_only = Map.delete(proposal.settings, "eval_start_seed")
    assert Launch.held_out_seed_coverage(train_only).status == "disabled"

    assert %{"test" => %{status: "disabled"}} =
             Launch.series_held_out_coverage([
               %{
                 "manifest" =>
                   Map.merge(train_only, %{
                     "phase" => "train",
                     "series_id" => "test",
                     "round" => 1
                   })
               }
             ])

    assert {:error,
            %{"details" => %{"issues" => [%{"field" => "start_seed", "code" => "UNKNOWN_FIELD"}]}}} =
             Launch.resolve_launch_proposal(%{"config" => Map.put(fresh, "start_seed", 10)})

    digest = String.duplicate("c", 64)

    checkpoint = %{
      "digest" => digest,
      "series" => "old",
      "round" => 4,
      "width" => 16,
      "layers" => 1,
      "heads" => 2,
      "step" => 100,
      "strategicStep" => 50
    }

    resume = %{
      "launchMode" => "resume",
      "starting" => digest,
      "rounds" => 1,
      "runsPerRound" => 2,
      "evalRuns" => 0
    }

    assert {:ok, resumed} =
             Launch.resolve_launch_proposal(%{"config" => resume, "revisions" => [checkpoint]})

    assert resumed.provenance["parent_model_revision"] == digest
    assert resumed.architecture["width"] == 16
    assert resumed.provenance["launch_mode"] == "resume"
    assert resumed.provenance["optimizer_state"] == "restored"

    assert Map.take(resumed.settings, Map.keys(fixed_settings)) == fixed_settings

    assert {:error,
            %{"code" => "ARCHITECTURE_MISMATCH", "field" => "heads", "message" => message}} =
             Launch.resolve_launch_proposal(%{
               "config" => Map.put(resume, "heads", 4),
               "revisions" => [checkpoint],
               "strictResumeArchitecture" => true
             })

    assert message =~ "heads"
  end

  test "builds a bounded preview schedule and reports resume checkpoint limitations" do
    config = %{
      "launchMode" => "fresh",
      "initSeed" => 8,
      "rounds" => 8,
      "runsPerRound" => 2,
      "evalRuns" => 4
    }

    assert {:ok, preview} =
             Launch.build_launch_preview(%{"config" => config, "scheduleLimit" => 4})

    assert preview["valid"]
    assert preview["schedule"]["summarized"]
    assert length(preview["schedule"]["rounds"]) == 4
    assert preview["schedule"]["omittedRounds"] == 4
    refute Map.has_key?(preview["resolved"], "chunkSize")
    refute Map.has_key?(preview["resolved"], "replay")
    assert preview["resolved"]["runsPerRound"] == 2
    assert preview["resolved"]["evaluation"]["evalRuns"] == 4

    for {observation, code} <- [
          {%{"replicaState" => "cached_offline"}, "OFFLINE_CACHED_OBSERVATION"},
          {%{"connectionState" => "connecting"}, "OFFLINE_CACHED_OBSERVATION"},
          {%{"connectionState" => "connected"}, "PARTIAL_OBSERVATION"},
          {%{"connectionState" => "synced", "applyingSync" => true}, "PARTIAL_OBSERVATION"}
        ] do
      assert {:ok, %{"warnings" => [%{"code" => ^code}]}} =
               Launch.build_launch_preview(%{"config" => config, "observation" => observation})
    end
  end

  test "checks final panel coverage and prepares final evaluation manifests" do
    parent = String.duplicate("a", 64)
    trained = String.duplicate("b", 64)

    runs = [
      %{
        "manifest" => %{
          "phase" => "train",
          "series_id" => "root",
          "round" => 1,
          "start_seed" => 100,
          "chunk_count" => 8,
          "rounds" => 1,
          "model_revision" => parent,
          "launch_mode" => "fresh",
          "width" => 16,
          "layers" => 1,
          "heads" => 2
        },
        "training" => %{"model_revision" => trained}
      },
      %{
        "manifest" => %{
          "phase" => "train",
          "series_id" => "child",
          "round" => 1,
          "start_seed" => 200,
          "chunk_count" => 4,
          "rounds" => 1,
          "eval_runs" => 4,
          "eval_start_seed" => 1_000,
          "strategic_replay_rounds" => 2,
          "tactical_replay_rounds" => 9,
          "model_revision" => parent,
          "launch_mode" => "resume",
          "parent_model_revision" => parent,
          "width" => 16,
          "layers" => 1,
          "heads" => 2
        },
        "training" => %{"model_revision" => trained}
      }
    ]

    panel = %{
      "start_seed" => 2_000_000,
      "eval_runs" => 4,
      "simulations" => 4,
      "character" => "all",
      "ascension" => 0
    }

    inspection =
      Launch.inspect_final_panel(
        "child",
        %{"panel" => panel, "checkpoints" => %{"baseline" => parent, "candidate" => trained}},
        runs
      )

    assert inspection["coverage"].status == "disjoint"

    assert Launch.validate_final_panel_reservation(
             "child",
             %{panel | "start_seed" => 1_004},
             runs
           ) == %{"ok" => true}

    assert %{
             "ok" => false,
             "error" => "INVALID_FINAL_PANEL",
             "field" => "final-start-seed",
             "message" => message
           } =
             Launch.validate_final_panel_reservation(
               "child",
               %{panel | "start_seed" => 1_002},
               runs
             )

    assert message =~ "development panel"

    assert %{"ok" => true, "manifests" => manifests} =
             Launch.prepare_final_comparison("child", panel, parent, trained, "engine", runs)

    assert manifests["baseline"]["id"] == "child:final:baseline"
    assert manifests["candidate"]["eval_role"] == "candidate"
    assert manifests["baseline"]["strategic_replay_rounds"] == 1
    assert manifests["baseline"]["tactical_replay_rounds"] == 3

    record = %{
      "series_id" => "child",
      "panel" => panel,
      "comparison" => %{
        "baseline" => %{"model_revision" => parent, "width" => 16, "layers" => 1, "heads" => 2},
        "candidate" => %{"model_revision" => trained, "width" => 16, "layers" => 1, "heads" => 2}
      }
    }

    final_runs = [
      %{"manifest" => manifests["baseline"]},
      %{"manifest" => manifests["candidate"]}
    ]

    assert Launch.final_panel_conflicts(%{"child" => record}, final_runs) == %{}

    conflicting_runs = [
      %{"manifest" => manifests["baseline"]},
      %{"manifest" => Map.put(manifests["candidate"], "simulations", 17)}
    ]

    assert Launch.final_panel_conflicts(%{"child" => record}, conflicting_runs)["child"] =~
             "Final candidate"

    assert Launch.plan_final_reconciliation(record, runs, "engine").status == "publish"
  end

  test "prepares a completed series extension and protects the reserved final panel" do
    initial = String.duplicate("d", 64)
    trained = String.duplicate("e", 64)

    manifest = %{
      "id" => "series:1",
      "series_id" => "series",
      "round" => 1,
      "rounds" => 1,
      "phase" => "train",
      "workload" => "campaign_self_play",
      "start_seed" => 201,
      "chunk_size" => 1,
      "chunk_count" => 4,
      "engine_version" => String.duplicate("f", 64),
      "model_revision" => initial,
      "simulations" => 4,
      "ascension" => 0,
      "width" => 16,
      "heads" => 2,
      "layers" => 1,
      "learning_rate" => 0.003,
      "eval_runs" => 0,
      "character" => "all",
      "strategic_replay_rounds" => 1,
      "tactical_replay_rounds" => 3,
      "launch_mode" => "fresh",
      "optimizer_state" => "fresh",
      "init_seed" => 1,
      "created_at" => 1_700_000_000_000,
      "room" => "main",
      "signature" => String.duplicate("0", 128)
    }

    run = %{
      "manifest" => manifest,
      "lifecycle" => %{"status" => "active"},
      "result_count" => 4,
      "training" => %{"model_revision" => trained}
    }

    assert {:ok, next} = Launch.prepare_extension("series", 1, nil, [run], %{})
    assert next["id"] == "series:2"
    assert next["round"] == 2
    assert next["start_seed"] == 205
    assert next["model_revision"] == trained

    assert {:error, %{"code" => "FINAL_PANEL_OVERLAP"}} =
             Launch.prepare_extension(
               "series",
               1,
               %{"panel" => %{"start_seed" => 207, "eval_runs" => 2}},
               [run],
               %{}
             )

    published = %{
      "manifest" => %{
        "series_id" => "series",
        "phase" => "eval",
        "eval_panel" => "final",
        "eval_role" => "baseline",
        "eval_start_seed" => 207,
        "eval_runs" => 2
      }
    }

    assert {:error, %{"code" => "FINAL_PANEL_OVERLAP", "message" => message}} =
             Launch.prepare_extension("series", 1, nil, [run, published])

    assert message =~ "published final panel (baseline) (207–208)"

    for {entry, code} <- [
          {Map.put(run, "reissue_count", 1), "SERIES_REISSUING"},
          {Map.put(run, "lifecycle", %{"status" => "canceled"}), "SERIES_CANCELED"},
          {put_in(run, ["manifest", "eval_runs"], 2), "SERIES_INCOMPLETE"},
          {put_in(run, ["manifest", "rounds"], 2), "SERIES_INCOMPLETE"}
        ] do
      assert {:error, %{"code" => ^code}} = Launch.prepare_extension("series", 1, nil, [entry])
    end
  end

  test "ancestry detects missing checkpoints, cycles and missing preceding rounds" do
    assert %{complete: false, missing: [%{"kind" => "missing_checkpoint"}]} =
             SpireSwarm.Launch.Seeds.collect_ancestor_training_ranges("missing", [])

    run = %{
      "manifest" => %{
        "phase" => "train",
        "series_id" => "s",
        "round" => 2,
        "model_revision" => "same",
        "start_seed" => 100,
        "chunk_count" => 2
      },
      "training" => %{"model_revision" => "same"}
    }

    assert %{complete: false, missing: missing} =
             SpireSwarm.Launch.Seeds.collect_ancestor_training_ranges("same", [run])

    assert Enum.any?(missing, &(&1["kind"] == "cycle"))
  end
end
