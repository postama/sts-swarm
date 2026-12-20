import assert from "node:assert/strict";
import test from "node:test";
import { collectAncestorTrainingRanges, heldOutSeedCoverage, launchIssue, launchWorkload } from "./experiment_launch.js";

const digest = (char) => char.repeat(64);

function trainRun(series, round, {
  start_seed, chunk_count = 8, rounds = 3, model_revision = digest("0"), trained_revision,
  launch_mode, init_seed, parent_model_revision, optimizer_state,
} = {}) {
  return {
    manifest: {
      id: `${series}:${round}`, series_id: series, round, rounds, phase: "train",
      start_seed, chunk_count, model_revision,
      ...(launch_mode ? { launch_mode } : {}),
      ...(init_seed !== undefined ? { init_seed } : {}),
      ...(parent_model_revision ? { parent_model_revision } : {}),
      ...(optimizer_state ? { optimizer_state } : {}),
    },
    training: trained_revision ? { model_revision: trained_revision } : undefined,
  };
}

test("workload repeats both training and held-out runs each round", () => {
  assert.deepEqual(launchWorkload(3, 8, 8), { training: 24, heldOut: 24, total: 48 });
  assert.deepEqual(launchWorkload(2, 5, 0), { training: 10, heldOut: 0, total: 10 });
  assert.equal(launchWorkload(undefined, 8, 8), undefined);
});

test("validation identifies the field for incompatible heads and invalid seed ranges", () => {
  const config = {
    launch_mode: "fresh", init_seed: 777, start_seed: 101, chunk_count: 8, rounds: 3,
    width: 16, heads: 2, eval_runs: 8, eval_start_seed: 125,
  };
  assert.equal(launchIssue(config), undefined);
  assert.equal(launchIssue({ ...config, init_seed: -1 })[0], "init-seed");
  assert.equal(launchIssue({ ...config, launch_mode: "resume", parent_model_revision: undefined })[0], "starting");
  assert.equal(launchIssue({ ...config, heads: 3 })[0], "heads");
  assert.equal(launchIssue({ ...config, start_seed: Number.MAX_SAFE_INTEGER })[0], "seed");
  assert.equal(launchIssue({ ...config, eval_start_seed: Number.MAX_SAFE_INTEGER })[0], "eval-start-seed");
  assert.match(launchIssue({ ...config, eval_start_seed: 124 })[1], /101–124/);
  assert.equal(launchIssue({ ...config, eval_start_seed: 124, eval_runs: 0 }), undefined);
});

test("ancestor seed validation catches multi-generation overlaps and accepts disjoint panels", () => {
  const experiments = [
    trainRun("root", 1, {
      start_seed: 101, trained_revision: digest("a"),
      launch_mode: "fresh", init_seed: 55, optimizer_state: "fresh",
    }),
    trainRun("root", 2, {
      start_seed: 109, model_revision: digest("a"), trained_revision: digest("b"),
      launch_mode: "fresh", init_seed: 55, optimizer_state: "fresh",
    }),
    trainRun("root", 3, {
      start_seed: 117, model_revision: digest("b"), trained_revision: digest("c"),
      launch_mode: "fresh", init_seed: 55, optimizer_state: "fresh",
    }),
    trainRun("mid", 1, {
      start_seed: 201, model_revision: digest("b"), trained_revision: digest("d"),
      launch_mode: "resume", parent_model_revision: digest("b"), optimizer_state: "restored",
    }),
  ];

  // Resuming from mid:1 inherits mid:1 (201-208) and root:1..2 (101-116), but not root:3 (117-124).
  const ancestry = collectAncestorTrainingRanges(digest("d"), experiments);
  assert.equal(ancestry.complete, true);
  assert.deepEqual(ancestry.ranges, [
    { seriesId: "mid", upToRound: 1, start: 201, end: 208 },
    { seriesId: "root", upToRound: 2, start: 101, end: 116 },
  ]);

  const base = {
    launch_mode: "resume", parent_model_revision: digest("d"),
    start_seed: 301, chunk_count: 8, rounds: 2, width: 16, heads: 2, eval_runs: 8,
  };
  const overlapRoot = launchIssue({ ...base, eval_start_seed: 110 }, experiments);
  assert.equal(overlapRoot[0], "eval-start-seed");
  assert.match(overlapRoot[1], /101–116 from root/);

  const overlapMid = launchIssue({ ...base, eval_start_seed: 205 }, experiments);
  assert.equal(overlapMid[0], "eval-start-seed");
  assert.match(overlapMid[1], /201–208 from mid/);

  // Seeds 117-124 were only seen in root round 3 (after root round 2's checkpoint), so they are disjoint.
  assert.equal(launchIssue({ ...base, eval_start_seed: 117 }, experiments), undefined);
  const disjoint = heldOutSeedCoverage({ ...base, eval_start_seed: 1_000_000 }, experiments);
  assert.equal(disjoint.status, "disjoint");
  assert.equal(disjoint.ancestryComplete, true);
  assert.deepEqual(disjoint.overlaps, []);
});

test("incomplete ancestry surfaces unknown coverage while still rejecting known overlaps", () => {
  const missingParent = {
    launch_mode: "resume", parent_model_revision: digest("f"),
    start_seed: 401, chunk_count: 8, rounds: 2, width: 16, heads: 2, eval_runs: 8, eval_start_seed: 1_000_000,
  };
  const missingCoverage = heldOutSeedCoverage(missingParent, []);
  assert.equal(missingCoverage.status, "unknown");
  assert.equal(missingCoverage.ancestryComplete, false);
  assert.deepEqual(missingCoverage.missing, [{ kind: "missing_checkpoint", revision: digest("f") }]);
  assert.equal(launchIssue(missingParent, []), undefined);

  const historicalExperiments = [
    trainRun("legacy", 2, { start_seed: 109, trained_revision: digest("e") }),
  ];
  const fromHistorical = {
    launch_mode: "resume", parent_model_revision: digest("e"),
    start_seed: 401, chunk_count: 8, rounds: 2, width: 16, heads: 2, eval_runs: 8, eval_start_seed: 1_000_000,
  };
  const unknownCoverage = heldOutSeedCoverage(fromHistorical, historicalExperiments);
  assert.equal(unknownCoverage.status, "unknown");
  assert.equal(unknownCoverage.ancestryComplete, false);
  assert.deepEqual(unknownCoverage.missing, [
    { kind: "missing_rounds", seriesId: "legacy", missingRounds: [1] },
    { kind: "historical_ancestor", seriesId: "legacy" },
  ]);

  // Even with incomplete ancestry, an overlap with a known ancestor round is rejected.
  const knownOverlap = launchIssue({ ...fromHistorical, eval_start_seed: 112 }, historicalExperiments);
  assert.equal(knownOverlap[0], "eval-start-seed");
  assert.match(knownOverlap[1], /109–116 from legacy/);
});
