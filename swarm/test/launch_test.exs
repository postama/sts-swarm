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

    ancestry = Launch.collect_ancestor_training_ranges(String.duplicate("b", 64), runs)
    assert ancestry.complete
    assert [%{"seriesId" => "old", "start" => 500, "end" => 509}] = ancestry.ranges
  end

  test "resolves fresh and resumed launch proposals using concrete learned checkpoints" do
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

    assert Launch.final_panel_coverage("child", panel, runs, %{
             "baseline" => parent,
             "candidate" => trained
           }).status == "disjoint"

    assert Launch.final_panel_issue("child", %{panel | "start_seed" => 1_004}, runs) == nil

    assert {"final-start-seed", message} =
             Launch.final_panel_issue("child", %{panel | "start_seed" => 1_002}, runs)

    assert message =~ "development panel"

    series = Map.put(hd(runs)["manifest"], "series_id", "child")
    baseline = %{"model_revision" => parent, "width" => 16, "layers" => 1, "heads" => 2}
    candidate = %{"model_revision" => trained, "width" => 16, "layers" => 1, "heads" => 2}
    manifests = Launch.prepare_final_eval_manifests(series, panel, baseline, candidate, "engine")
    assert manifests["baseline"]["id"] == "child:final:baseline"
    assert manifests["candidate"]["eval_role"] == "candidate"
    assert Launch.final_manifest_matches?(manifests["baseline"], manifests["baseline"])

    assert Launch.plan_final_reconciliation(
             %{
               "comparison" => %{"baseline" => baseline, "candidate" => candidate},
               "panel" => panel
             },
             series,
             %{},
             "engine"
           ).status == "publish"
  end
end
