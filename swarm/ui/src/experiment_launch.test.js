import { otpControlVm } from "../../web/otp_bridge.mjs";
import assert from "node:assert/strict";
import test from "node:test";
import { sha256 } from "../../web/blobs.mjs";
import { encodeBrowserModel } from "../../web/browser_model.mjs";
import { campaignSchemaFor, decodeCampaignModel, encodeCampaignModel, freshCampaignModel } from "../../web/campaign_model.mjs";
import { signAdmin } from "../../web/protocol.mjs";
import {
  buildLaunchPreview, collectAncestorTrainingRanges, compatibleFinalCheckpoints, finalPanelConflict,
  finalPanelCoverage, finalPanelIssue, heldOutSeedCoverage, launchIssue, launchWorkload,
  planFinalReconciliation, prepareExtensionManifest, prepareFinalEvalManifests,
  prepareLaunchManifest, resolveLaunchProposal, suggestedFinalStartSeed,
} from "./experiment_launch.js";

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
    trainRun("legacy", 2, { start_seed: 109, model_revision: digest("9"), trained_revision: digest("e") }),
  ];
  const fromHistorical = {
    launch_mode: "resume", parent_model_revision: digest("e"),
    start_seed: 401, chunk_count: 8, rounds: 2, width: 16, heads: 2, eval_runs: 8, eval_start_seed: 1_000_000,
  };
  const unknownCoverage = heldOutSeedCoverage(fromHistorical, historicalExperiments);
  assert.equal(unknownCoverage.status, "unknown");
  assert.equal(unknownCoverage.ancestryComplete, false);
  assert.deepEqual(unknownCoverage.missing, [
    { kind: "missing_checkpoint", revision: digest("9") },
  ]);

  // Even with incomplete ancestry, an overlap with a known ancestor round is rejected.
  const knownOverlap = launchIssue({ ...fromHistorical, eval_start_seed: 112 }, historicalExperiments);
  assert.equal(knownOverlap[0], "eval-start-seed");
  assert.match(knownOverlap[1], /109–116 from legacy/);
});

test("checkpoint-link verification requires round-to-round producer links and rejects verified overlaps", () => {
  const brokenLinkExperiments = [
    // Fresh round 1 manifest is present, but its training report is missing.
    trainRun("broken", 1, {
      start_seed: 101, model_revision: digest("1"),
      launch_mode: "fresh", init_seed: 55, optimizer_state: "fresh",
    }),
    // Round 2 has a training report, but its starting checkpoint cannot be traced to round 1.
    trainRun("broken", 2, {
      start_seed: 109, model_revision: digest("2"), trained_revision: digest("3"),
      launch_mode: "fresh", init_seed: 55, optimizer_state: "fresh",
    }),
  ];

  const ancestry = collectAncestorTrainingRanges(digest("3"), brokenLinkExperiments);
  assert.equal(ancestry.complete, false);
  assert.deepEqual(ancestry.ranges, [
    { seriesId: "broken", upToRound: 2, start: 109, end: 116 },
  ]);
  assert.deepEqual(ancestry.missing, [
    { kind: "missing_checkpoint", revision: digest("2") },
  ]);

  const resumed = {
    launch_mode: "resume", parent_model_revision: digest("3"),
    start_seed: 201, chunk_count: 8, rounds: 2, width: 16, heads: 2, eval_runs: 8, eval_start_seed: 1_000_000,
  };
  const coverage = heldOutSeedCoverage(resumed, brokenLinkExperiments);
  assert.equal(coverage.status, "unknown");
  assert.equal(coverage.ancestryComplete, false);
  assert.equal(launchIssue(resumed, brokenLinkExperiments), undefined);

  // Overlapping round 2's verified training range (109-116) is still rejected despite the broken earlier link.
  const overlapRound2 = launchIssue({ ...resumed, eval_start_seed: 110 }, brokenLinkExperiments);
  assert.equal(overlapRound2[0], "eval-start-seed");
  assert.match(overlapRound2[1], /109–116 from broken/);

  // Adding round 1's matching training report completes the checkpoint chain and makes coverage disjoint.
  const completeExperiments = [
    trainRun("broken", 1, {
      start_seed: 101, model_revision: digest("1"), trained_revision: digest("2"),
      launch_mode: "fresh", init_seed: 55, optimizer_state: "fresh",
    }),
    brokenLinkExperiments[1],
  ];
  const completeCoverage = heldOutSeedCoverage(resumed, completeExperiments);
  assert.equal(completeCoverage.status, "disjoint");
  assert.equal(completeCoverage.ancestryComplete, true);
  assert.deepEqual(completeCoverage.ancestorRanges, [
    { seriesId: "broken", upToRound: 2, start: 101, end: 116 },
  ]);
});

test("fresh launch uses an independent init_seed with fresh optimizer state, and resume resolves latest with restored optimizer state", async () => {
  const architecture = { width: 16, heads: 2, layers: 1 };
  const schema = campaignSchemaFor(architecture);
  const blobs = new Map();
  const putBlob = async (bytes) => {
    const hash = await sha256(bytes);
    blobs.set(hash, bytes);
    return hash;
  };

  // 1. Fresh launch where init_seed (777) differs from training start_seed (101).
  const freshManifest = await prepareLaunchManifest({
    config: {
      launch_mode: "fresh", starting: "fresh", init_seed: 777, start_seed: 101,
      rounds: 2, chunk_count: 4, ascension: 0, simulations: 4, learning_rate: 0.003,
      ...architecture, eval_runs: 4, eval_start_seed: 1000, character: "ironclad",
    },
    id: "fresh-series",
    engineVersion: "a".repeat(64),
    createFreshCheckpoint: (initSeed, arch) => putBlob(freshCampaignModel(initSeed, campaignSchemaFor(arch))),
    loadLearnedCheckpoint: () => { throw new Error("should not load learned checkpoint"); },
  });

  assert.equal(freshManifest.launch_mode, "fresh");
  assert.equal(freshManifest.optimizer_state, "fresh");
  assert.equal(freshManifest.init_seed, 777);
  assert.equal(freshManifest.start_seed, 101);
  assert.equal(Object.hasOwn(freshManifest, "parent_model_revision"), false);

  const decodedFresh = decodeCampaignModel(blobs.get(freshManifest.model_revision), schema);
  assert.equal(decodedFresh.tactical.optimizer.step, 0);
  assert.equal(decodedFresh.strategic.optimizer.step, 0);
  assert.ok(decodedFresh.tactical.optimizer.first.every((value) => value === 0));
  assert.ok(decodedFresh.strategic.optimizer.first.every((value) => value === 0));
  const fromTrainSeedDigest = await sha256(freshCampaignModel(101, schema));
  assert.notEqual(freshManifest.model_revision, fromTrainSeedDigest);

  // 2. Create a trained checkpoint with nonzero optimizer history for both Tactical and Strategic.
  const base = decodeCampaignModel(freshCampaignModel(777, schema), schema);
  base.tactical.optimizer.step = 19;
  base.tactical.optimizer.first[0] = 0.25;
  base.tactical.optimizer.second[0] = 0.04;
  base.strategic.optimizer.step = 7;
  base.strategic.optimizer.first[0] = -0.125;
  base.strategic.optimizer.second[0] = 0.02;
  const trainedBytes = encodeCampaignModel(
    encodeBrowserModel(base.strategic.weights, base.strategic.optimizer, schema.strategic),
    encodeBrowserModel(base.tactical.weights, base.tactical.optimizer, schema),
  );
  const parentDigest = await putBlob(trainedBytes);
  const parentRevision = {
    digest: parentDigest, step: 19, strategicStep: 7, series: "fresh-series", round: 1, ...architecture,
  };
  const experiments = [{ manifest: freshManifest, training: { model_revision: parentDigest } }];

  // Resuming with starting="latest" must persist the exact resolved parent checkpoint digest.
  let loadedRevision;
  const resumedManifest = await prepareLaunchManifest({
    config: {
      launch_mode: "resume", starting: "latest", start_seed: 201,
      rounds: 2, chunk_count: 4, ascension: 0, simulations: 4, learning_rate: 0.003,
      eval_runs: 4, eval_start_seed: 1000, character: "ironclad",
    },
    id: "resumed-series",
    engineVersion: "a".repeat(64),
    revisions: [parentRevision],
    learnedModels: new Map([[parentDigest, parentRevision]]),
    experiments,
    createFreshCheckpoint: () => { throw new Error("should not create fresh checkpoint"); },
    loadLearnedCheckpoint: async (revision) => {
      loadedRevision = revision;
      const decoded = decodeCampaignModel(blobs.get(revision.digest), schema);
      assert.equal(decoded.tactical.optimizer.step, 19);
      assert.equal(decoded.strategic.optimizer.step, 7);
    },
  });

  assert.equal(loadedRevision, parentRevision);
  assert.equal(resumedManifest.launch_mode, "resume");
  assert.equal(resumedManifest.optimizer_state, "restored");
  assert.equal(resumedManifest.parent_model_revision, parentDigest);
  assert.equal(resumedManifest.model_revision, parentDigest);
  assert.equal(Object.hasOwn(resumedManifest, "init_seed"), false);
  const decodedResumed = decodeCampaignModel(blobs.get(resumedManifest.model_revision), schema);
  assert.equal(decodedResumed.tactical.optimizer.step, 19);
  assert.equal(decodedResumed.tactical.optimizer.first[0], 0.25);
  assert.equal(decodedResumed.strategic.optimizer.step, 7);
  assert.equal(decodedResumed.strategic.optimizer.first[0], -0.125);

  // Resuming with held-out seeds overlapping ancestor training seeds (101-104) is rejected.
  await assert.rejects(
    prepareLaunchManifest({
      config: {
        launch_mode: "resume", starting: "latest", start_seed: 201,
        rounds: 2, chunk_count: 4, ascension: 0, simulations: 4, learning_rate: 0.003,
        eval_runs: 4, eval_start_seed: 102, character: "ironclad",
      },
      id: "overlapping-resume",
      engineVersion: "a".repeat(64),
      revisions: [parentRevision],
      learnedModels: new Map([[parentDigest, parentRevision]]),
      experiments,
      createFreshCheckpoint: () => { throw new Error("unexpected"); },
      loadLearnedCheckpoint: () => { throw new Error("should fail before loading"); },
    }),
    /overlap ancestor training seeds \(101–104 from fresh-series\)/,
  );
});

test("series extension preserves launch provenance and rechecks own and ancestor seed ranges", async () => {
  const { privateKey } = await crypto.subtle.generateKey("Ed25519", true, ["sign", "verify"]);
  const parentDigest = digest("b");
  const childDigest = digest("c");
  const ancestor = trainRun("ancestor", 1, {
    start_seed: 101, chunk_count: 4, rounds: 1, trained_revision: parentDigest,
    launch_mode: "fresh", init_seed: 55, optimizer_state: "fresh",
  });
  const resumedRound1 = await signAdmin(otpControlVm, "manifest", {
    id: "child:1", series_id: "child", round: 1, rounds: 1, phase: "train",
    workload: "campaign_self_play", start_seed: 201, chunk_size: 1, chunk_count: 4,
    engine_version: "a".repeat(64), model_revision: parentDigest, simulations: 4,
    ascension: 0, width: 16, heads: 2, layers: 1, learning_rate: 0.003,
    eval_runs: 4, eval_start_seed: 209, character: "all",
    strategic_replay_rounds: 1, tactical_replay_rounds: 3,
    launch_mode: "resume", optimizer_state: "restored", parent_model_revision: parentDigest,
  }, "experiments", privateKey);

  const experiments = [ancestor, { manifest: resumedRound1, training: { model_revision: childDigest } }];

  // Extending by 1 round trains on 205..208 (disjoint from eval 209..212 and ancestor 101..104).
  const extended = prepareExtensionManifest(resumedRound1, { model_revision: childDigest }, 1, experiments);
  assert.equal(extended.round, 2);
  assert.equal(extended.rounds, 2);
  assert.equal(extended.start_seed, 205);
  assert.equal(extended.model_revision, childDigest);
  assert.equal(extended.launch_mode, "resume");
  assert.equal(extended.optimizer_state, "restored");
  assert.equal(extended.parent_model_revision, parentDigest);

  // Extending by 2 rounds would train on 205..212, overlapping eval 209..212.
  assert.throws(
    () => prepareExtensionManifest(resumedRound1, { model_revision: childDigest }, 2, experiments),
    /outside the training range \(201–212\)/,
  );

  // If an ancestor overlap is present, extension rejects it too.
  const overlappingEval = { ...resumedRound1, eval_start_seed: 102 };
  assert.throws(
    () => prepareExtensionManifest(overlappingEval, { model_revision: childDigest }, 1, experiments),
    /overlap ancestor training seeds \(101–104 from ancestor\)/,
  );
});

test("final panel coverage checks disjointness, dev/training/ancestor overlaps, incomplete ancestry, and series extension", async () => {
  const { privateKey } = await crypto.subtle.generateKey("Ed25519", true, ["sign", "verify"]);
  const freshInit = digest("1");
  const rootR1 = digest("2");
  const rootR2 = digest("3");
  const childR1 = digest("4");
  const externalTrained = digest("5");

  const experiments = [
    trainRun("root", 1, {
      start_seed: 101, chunk_count: 8, rounds: 2, model_revision: freshInit, trained_revision: rootR1,
      launch_mode: "fresh", init_seed: 55, optimizer_state: "fresh",
    }),
    trainRun("root", 2, {
      start_seed: 109, chunk_count: 8, rounds: 2, model_revision: rootR1, trained_revision: rootR2,
      launch_mode: "fresh", init_seed: 55, optimizer_state: "fresh",
    }),
    {
      manifest: {
        id: "child:1", series_id: "child", round: 1, rounds: 1, phase: "train",
        start_seed: 201, chunk_count: 4, eval_runs: 4, eval_start_seed: 1000,
        model_revision: rootR1, launch_mode: "resume", parent_model_revision: rootR1,
        optimizer_state: "restored", width: 16, layers: 1, heads: 2,
      },
      training: { model_revision: childR1 },
    },
    trainRun("other", 1, {
      start_seed: 501, chunk_count: 8, rounds: 1, model_revision: digest("8"), trained_revision: externalTrained,
      launch_mode: "fresh", init_seed: 77, optimizer_state: "fresh",
    }),
  ];

  const basePanel = { start_seed: 2_000_000, eval_runs: 4, simulations: 4, character: "all", ascension: 0 };

  // Disjoint final panel with fresh initial baseline + trained candidate (complete ancestry).
  const freshAncestry = collectAncestorTrainingRanges(freshInit, experiments);
  assert.equal(freshAncestry.complete, true);
  assert.deepEqual(freshAncestry.ranges, []);

  const disjoint = finalPanelCoverage("child", basePanel, experiments, {
    baseline: freshInit,
    candidate: childR1,
  });
  assert.equal(disjoint.status, "disjoint");
  assert.equal(disjoint.ancestryComplete, true);
  assert.deepEqual(disjoint.overlaps, []);
  assert.equal(finalPanelIssue("child", basePanel, experiments, { baseline: freshInit, candidate: childR1 }), undefined);

  // Overlaps development panel (1000-1003).
  const devOverlap = finalPanelIssue("child", { ...basePanel, start_seed: 1002 }, experiments);
  assert.equal(devOverlap[0], "final-start-seed");
  assert.match(devOverlap[1], /disjoint from the development panel \(1000–1003\)/);

  // Overlaps series own training range (201-204).
  const selfOverlap = finalPanelIssue("child", { ...basePanel, start_seed: 203 }, experiments);
  assert.equal(selfOverlap[0], "final-start-seed");
  assert.match(selfOverlap[1], /series training range \(201–204\)/);

  // Overlaps series ancestor training range (root:1 = 101-108).
  const seriesAncestorOverlap = finalPanelIssue("child", { ...basePanel, start_seed: 105 }, experiments);
  assert.equal(seriesAncestorOverlap[0], "final-start-seed");
  assert.match(seriesAncestorOverlap[1], /series ancestor training seeds \(101–108 from root\)/);

  // Overlaps candidate checkpoint ancestor training range (other:1 = 501-508).
  const candidateOverlap = finalPanelIssue(
    "child", { ...basePanel, start_seed: 504 }, experiments,
    { baseline: childR1, candidate: externalTrained },
  );
  assert.equal(candidateOverlap[0], "final-start-seed");
  assert.match(candidateOverlap[1], /candidate checkpoint ancestor training seeds \(501–508 from other\)/);

  // Incomplete ancestry (missing checkpoint) surfaces unknown coverage while still rejecting known overlaps.
  const unknown = finalPanelCoverage("child", basePanel, experiments, {
    baseline: digest("f"),
    candidate: childR1,
  });
  assert.equal(unknown.status, "unknown");
  assert.equal(unknown.ancestryComplete, false);
  assert.deepEqual(unknown.baseline.missing, [{ kind: "missing_checkpoint", revision: digest("f") }]);
  assert.equal(finalPanelIssue("child", basePanel, experiments, { baseline: digest("f"), candidate: childR1 }), undefined);
  assert.match(
    finalPanelIssue("child", { ...basePanel, start_seed: 1001 }, experiments, { baseline: digest("f"), candidate: childR1 })[1],
    /development panel/,
  );

  // Suggested start seed avoids known overlaps.
  assert.equal(suggestedFinalStartSeed("child", 4, experiments), 2_000_000);

  // Series extension rechecks reserved final panel and rejects consuming reserved seeds.
  const signedRound1 = await signAdmin(otpControlVm, "manifest", {
    id: "child:1", series_id: "child", round: 1, rounds: 1, phase: "train",
    workload: "campaign_self_play", start_seed: 201, chunk_size: 1, chunk_count: 4,
    engine_version: "a".repeat(64), model_revision: rootR1, simulations: 4,
    ascension: 0, width: 16, heads: 2, layers: 1, learning_rate: 0.003,
    eval_runs: 4, eval_start_seed: 1000, character: "all",
    strategic_replay_rounds: 1, tactical_replay_rounds: 3,
    launch_mode: "resume", optimizer_state: "restored", parent_model_revision: rootR1,
  }, "experiments", privateKey);

  const reservedNear = { panel: { start_seed: 209, eval_runs: 4 } };
  // Extending by 1 round trains 205..208 -> disjoint from 209..212 (allowed).
  assert.equal(prepareExtensionManifest(signedRound1, { model_revision: childR1 }, 1, experiments, reservedNear).round, 2);
  // Extending by 2 rounds trains 205..212 -> overlaps reserved final panel 209..212 (rejected).
  assert.throws(
    () => prepareExtensionManifest(signedRound1, { model_revision: childR1 }, 2, experiments, reservedNear),
    /overlap the reserved final panel \(209–212\)/,
  );

  // Even without a local reservation, a published baseline-only final manifest protects its seeds (105..108).
  const freshRound1 = await signAdmin(otpControlVm, "manifest", {
    id: "pub:1", series_id: "pub", round: 1, rounds: 1, phase: "train",
    workload: "campaign_self_play", start_seed: 101, chunk_size: 1, chunk_count: 4,
    engine_version: "a".repeat(64), model_revision: freshInit, simulations: 4,
    ascension: 0, width: 16, heads: 2, layers: 1, learning_rate: 0.003,
    eval_runs: 4, eval_start_seed: 1000, character: "all",
    strategic_replay_rounds: 1, tactical_replay_rounds: 3,
    launch_mode: "fresh", optimizer_state: "fresh", init_seed: 55,
  }, "experiments", privateKey);
  const publishedBaselineOnly = await signAdmin(otpControlVm, "manifest", {
    id: "pub:final:baseline", series_id: "pub", round: 1, rounds: 1, phase: "eval",
    eval_panel: "final", eval_role: "baseline",
    workload: "campaign_self_play", start_seed: 105, chunk_size: 1, chunk_count: 4,
    eval_start_seed: 105, eval_runs: 4,
    engine_version: "a".repeat(64), model_revision: rootR1, simulations: 4,
    ascension: 0, width: 16, heads: 2, layers: 1, learning_rate: 0.003,
    character: "all", strategic_replay_rounds: 1, tactical_replay_rounds: 3,
  }, "experiments", privateKey);
  const pubExperiments = [
    { manifest: freshRound1, training: { model_revision: rootR1 } },
    { manifest: publishedBaselineOnly },
  ];
  // Extending from round 1 (101..104) by 1 round starts at 105 -> overlaps published baseline-only final panel (105..108).
  assert.throws(
    () => prepareExtensionManifest(freshRound1, { model_revision: rootR1 }, 1, pubExperiments, null),
    /overlap the published final panel \(baseline\) \(105–108\)/,
  );
  // A disjoint published baseline-only final panel (200..203) allows extending at 105..108.
  const disjointPublished = {
    manifest: { ...publishedBaselineOnly, start_seed: 200, eval_start_seed: 200 },
  };
  const disjointExtended = prepareExtensionManifest(
    freshRound1, { model_revision: rootR1 }, 1,
    [{ manifest: freshRound1, training: { model_revision: rootR1 } }, disjointPublished],
    null,
  );
  assert.equal(disjointExtended.round, 2);
  assert.equal(disjointExtended.start_seed, 105);

  // prepareFinalEvalManifests uses identical settings and seeds for baseline and candidate.
  const checkpoints = compatibleFinalCheckpoints(signedRound1, experiments, [
    { digest: childR1, series: "child", round: 1, width: 16, layers: 1, heads: 2, step: 4, strategicStep: 2 },
    { digest: rootR1, series: "root", round: 1, width: 16, layers: 1, heads: 2, step: 4, strategicStep: 2 },
  ]);
  const baseline = checkpoints.find((c) => c.model_revision === rootR1);
  const candidate = checkpoints.find((c) => c.model_revision === childR1);
  const manifests = prepareFinalEvalManifests({
    seriesManifest: signedRound1,
    panel: basePanel,
    baseline,
    candidate,
    engineVersion: "a".repeat(64),
  });
  assert.equal(manifests.baseline.id, "child:final:baseline");
  assert.equal(manifests.candidate.id, "child:final:candidate");
  assert.equal(manifests.baseline.eval_panel, "final");
  assert.equal(manifests.candidate.eval_panel, "final");
  assert.equal(manifests.baseline.model_revision, rootR1);
  assert.equal(manifests.candidate.model_revision, childR1);
  for (const key of [
    "series_id", "phase", "eval_panel", "start_seed", "eval_start_seed", "eval_runs", "chunk_count",
    "simulations", "character", "ascension", "width", "layers", "heads", "engine_version",
  ]) {
    assert.equal(manifests.baseline[key], manifests.candidate[key], key);
  }
});

test("final panel reconciliation checks both roles before publishing and rejects mixed pairs", () => {
  const engineVersion = "a".repeat(64);
  const baselineRev = digest("1");
  const candidateRev = digest("2");
  const wrongRev = digest("9");
  const seriesManifest = {
    id: "s1:2", series_id: "s1", round: 2, rounds: 2, phase: "train",
    workload: "campaign_self_play", start_seed: 103, chunk_size: 1, chunk_count: 2,
    engine_version: engineVersion, model_revision: baselineRev, simulations: 1,
    ascension: 0, width: 16, layers: 1, heads: 2, learning_rate: 0.003,
    eval_runs: 2, eval_start_seed: 1_000_000, character: "all",
    strategic_replay_rounds: 1, tactical_replay_rounds: 3,
  };
  const record = {
    version: 1,
    series_id: "s1",
    panel: { start_seed: 105, eval_runs: 4, simulations: 1, character: "all", ascension: 0 },
    reserved_at: 1000,
    comparison: {
      frozen_at: 2000,
      baseline: { model_revision: baselineRev, width: 16, layers: 1, heads: 2 },
      candidate: { model_revision: candidateRev, width: 16, layers: 1, heads: 2 },
    },
  };
  const expected = prepareFinalEvalManifests({
    seriesManifest,
    panel: record.panel,
    baseline: record.comparison.baseline,
    candidate: record.comparison.candidate,
    engineVersion,
  });

  // 1. Freeze-only (neither role published): schedules both roles.
  const fromFreezeOnly = planFinalReconciliation(record, seriesManifest, {}, engineVersion);
  assert.equal(fromFreezeOnly.status, "publish");
  assert.deepEqual(fromFreezeOnly.toPublish.map(({ role }) => role), ["baseline", "candidate"]);
  assert.equal(fromFreezeOnly.toPublish[0].manifest.model_revision, baselineRev);
  assert.equal(fromFreezeOnly.toPublish[1].manifest.model_revision, candidateRev);

  // 2. Matching baseline only (candidate missing): schedules only candidate.
  const fromBaselineOnly = planFinalReconciliation(
    record, seriesManifest, { baseline: expected.baseline }, engineVersion,
  );
  assert.equal(fromBaselineOnly.status, "publish");
  assert.deepEqual(fromBaselineOnly.toPublish.map(({ role }) => role), ["candidate"]);
  assert.equal(fromBaselineOnly.toPublish[0].manifest.model_revision, candidateRev);

  // 3. Conflicting baseline with candidate missing: publishes NEITHER role and surfaces conflict.
  const wrongBaseline = { ...expected.baseline, model_revision: wrongRev };
  const conflictBaseline = planFinalReconciliation(
    record, seriesManifest, { baseline: wrongBaseline }, engineVersion,
  );
  assert.equal(conflictBaseline.status, "conflict");
  assert.deepEqual(conflictBaseline.toPublish, []);
  assert.match(conflictBaseline.error, /Final baseline manifest conflicts/);

  // 4. Conflicting candidate with baseline missing: publishes NEITHER role and surfaces conflict.
  const wrongCandidate = { ...expected.candidate, model_revision: wrongRev };
  const conflictCandidate = planFinalReconciliation(
    record, seriesManifest, { candidate: wrongCandidate }, engineVersion,
  );
  assert.equal(conflictCandidate.status, "conflict");
  assert.deepEqual(conflictCandidate.toPublish, []);
  assert.match(conflictCandidate.error, /Final candidate manifest conflicts/);

  // 5. Mixed pair (conflicting baseline + matching candidate) is flagged as a conflict and blocked in UI.
  assert.match(finalPanelConflict(record, { manifest: wrongBaseline }, { manifest: expected.candidate }), /baseline/);
  assert.match(finalPanelConflict(record, { manifest: expected.baseline }, { manifest: wrongCandidate }), /candidate/);
  assert.equal(finalPanelConflict(record, { manifest: expected.baseline }, { manifest: expected.candidate }), null);
});

test("buildLaunchPreview matches prepareLaunchManifest for fresh and resume without materializing checkpoints", async () => {
  const architecture = { width: 24, heads: 4, layers: 2 };
  const freshConfig = {
    launch_mode: "fresh",
    starting: "fresh",
    init_seed: 999,
    start_seed: 101,
    rounds: 3,
    chunk_count: 6,
    ascension: 2,
    simulations: 8,
    learning_rate: 0.002,
    ...architecture,
    eval_runs: 4,
    eval_start_seed: 5000,
    character: "silent",
    label: "  fresh preview parity  ",
  };

  const freshPreview = buildLaunchPreview({ config: freshConfig, experiments: [] });
  const freshManifest = await prepareLaunchManifest({
    config: freshConfig,
    id: "parity-fresh",
    engineVersion: digest("e"),
    createFreshCheckpoint: async () => digest("1"),
    loadLearnedCheckpoint: () => { throw new Error("unexpected"); },
  });

  assert.equal(freshPreview.valid, true);
  assert.equal(freshPreview.published, false);
  assert.equal(freshPreview.publishAuthorized, false);
  assert.equal(freshPreview.revalidationRequired, true);
  assert.equal(freshPreview.seriesId, null);
  assert.equal(freshPreview.modelRevision, null);
  assert.equal(freshPreview.resolved.character, freshManifest.character);
  assert.equal(freshPreview.resolved.ascension, freshManifest.ascension);
  assert.equal(freshPreview.resolved.label, freshManifest.label);
  assert.equal(freshPreview.resolved.launchMode, freshManifest.launch_mode);
  assert.equal(freshPreview.resolved.optimizerState, freshManifest.optimizer_state);
  assert.equal(freshPreview.resolved.initSeed, freshManifest.init_seed);
  assert.equal(freshPreview.resolved.parentModelRevision, null);
  assert.deepEqual(freshPreview.resolved.architecture, {
    width: freshManifest.width,
    layers: freshManifest.layers,
    heads: freshManifest.heads,
  });
  assert.equal(freshPreview.resolved.learningRate, freshManifest.learning_rate);
  assert.equal(freshPreview.resolved.simulations, freshManifest.simulations);
  assert.equal(freshPreview.resolved.runsPerRound, freshManifest.chunk_count);
  assert.equal(freshPreview.resolved.rounds, freshManifest.rounds);
  assert.deepEqual(freshPreview.workload, {
    trainingRuns: 18,
    heldOutRuns: 12,
    totalRuns: 30,
    simulationsPerDecision: 8,
    rounds: 3,
    runsPerRound: 6,
    evalRunsPerRound: 4,
  });
  assert.deepEqual(freshPreview.schedule.trainingRange, { start: 101, end: 118 });
  assert.deepEqual(freshPreview.schedule.heldOutRange, { start: 5000, end: 5003 });
  assert.equal(freshPreview.schedule.heldOutReuse, "same_seeds_each_round");
  assert.equal(freshPreview.schedule.summarized, false);
  assert.deepEqual(freshPreview.schedule.rounds, [
    { round: 1, train: { startSeed: 101, endSeed: 106, runs: 6 }, eval: { startSeed: 5000, endSeed: 5003, runs: 4 } },
    { round: 2, train: { startSeed: 107, endSeed: 112, runs: 6 }, eval: { startSeed: 5000, endSeed: 5003, runs: 4 } },
    { round: 3, train: { startSeed: 113, endSeed: 118, runs: 6 }, eval: { startSeed: 5000, endSeed: 5003, runs: 4 } },
  ]);
  assert.equal(freshPreview.seedCoverage.status, "disjoint");

  // Resume from "latest" resolves concrete revision and pinned architecture without fetching bytes.
  const parentDigest = digest("b");
  const parentRev = {
    digest: parentDigest,
    step: 42,
    strategicStep: 11,
    series: "parity-fresh",
    round: 1,
    ...architecture,
  };
  const experiments = [{ manifest: freshManifest, training: { model_revision: parentDigest } }];
  const resumeConfig = {
    launch_mode: "resume",
    starting: "latest",
    start_seed: 201,
    rounds: 2,
    chunk_count: 5,
    ascension: 2,
    simulations: 4,
    learning_rate: 0.001,
    eval_runs: 4,
    eval_start_seed: 6000,
    character: "silent",
  };

  const resumePreview = buildLaunchPreview({
    config: resumeConfig,
    revisions: [parentRev],
    learnedModels: new Map([[parentDigest, parentRev]]),
    experiments,
  });
  const resumeManifest = await prepareLaunchManifest({
    config: resumeConfig,
    id: "parity-resume",
    engineVersion: digest("e"),
    revisions: [parentRev],
    learnedModels: new Map([[parentDigest, parentRev]]),
    experiments,
    createFreshCheckpoint: () => { throw new Error("unexpected"); },
    loadLearnedCheckpoint: async () => {},
  });

  assert.equal(resumePreview.seriesId, null);
  assert.equal(resumePreview.modelRevision, null);
  assert.equal(resumePreview.resolved.launchMode, "resume");
  assert.equal(resumePreview.resolved.optimizerState, "restored");
  assert.equal(resumePreview.resolved.parentModelRevision, resumeManifest.parent_model_revision);
  assert.deepEqual(resumePreview.resolved.architecture, architecture);
  assert.deepEqual(resumePreview.checkpoint, {
    mode: "resume",
    requested: "latest",
    source: "latest",
    revision: parentDigest,
    seriesId: "parity-fresh",
    round: 1,
    step: 42,
    strategicStep: 11,
    architecture,
    bytesVerifiedAvailable: false,
  });
  assert.ok(resumePreview.warnings.some((w) => w.code === "CHECKPOINT_BYTES_NOT_VERIFIED"));

  // Explicit conflicting architecture on resume is rejected consistently by preview and strict CLI launch,
  // while the interactive dashboard path continues inheriting the checkpoint architecture.
  assert.throws(
    () => buildLaunchPreview({
      config: { ...resumeConfig, width: 16 },
      revisions: [parentRev],
      learnedModels: new Map([[parentDigest, parentRev]]),
      experiments,
    }),
    (err) => err?.code === "ARCHITECTURE_MISMATCH" && /cannot override width/.test(err.message),
  );
  await assert.rejects(
    prepareLaunchManifest({
      config: { ...resumeConfig, starting: parentDigest, width: 16 },
      id: "cli-width-mismatch",
      engineVersion: digest("e"),
      revisions: [parentRev],
      learnedModels: new Map([[parentDigest, parentRev]]),
      experiments,
      strictResumeArchitecture: true,
      requireConcreteCheckpoint: true,
      createFreshCheckpoint: () => { throw new Error("unexpected"); },
      loadLearnedCheckpoint: () => { throw new Error("should fail before loading"); },
    }),
    (err) => err?.code === "ARCHITECTURE_MISMATCH" && /cannot override width/.test(err.message),
  );
  await assert.rejects(
    prepareLaunchManifest({
      config: { ...resumeConfig, starting: "latest" },
      id: "cli-latest-disallowed",
      engineVersion: digest("e"),
      revisions: [parentRev],
      learnedModels: new Map([[parentDigest, parentRev]]),
      experiments,
      strictResumeArchitecture: true,
      requireConcreteCheckpoint: true,
      createFreshCheckpoint: () => { throw new Error("unexpected"); },
      loadLearnedCheckpoint: () => { throw new Error("should fail before loading"); },
    }),
    (err) => err?.code === "CONCRETE_CHECKPOINT_REQUIRED",
  );
  const dashboardResume = await prepareLaunchManifest({
    config: { ...resumeConfig, width: 16 },
    id: "dashboard-inherits-arch",
    engineVersion: digest("e"),
    revisions: [parentRev],
    learnedModels: new Map([[parentDigest, parentRev]]),
    experiments,
    createFreshCheckpoint: () => { throw new Error("unexpected"); },
    loadLearnedCheckpoint: async () => {},
  });
  assert.equal(dashboardResume.width, architecture.width);

  // Unavailable parent is rejected cleanly.
  assert.throws(
    () => resolveLaunchProposal({
      config: { ...resumeConfig, starting: digest("f") },
      revisions: [parentRev],
      learnedModels: new Map([[parentDigest, parentRev]]),
      experiments,
    }),
    /Choose a learned revision/,
  );
});

test("buildLaunchPreview summarizes large round schedules and surfaces incomplete ancestry and offline warnings", () => {
  const orphanDigest = digest("d");
  const orphanRev = {
    digest: orphanDigest,
    step: 10,
    strategicStep: 3,
    series: "orphan-series",
    round: 2,
    width: 16,
    layers: 1,
    heads: 2,
  };
  const preview = buildLaunchPreview({
    config: {
      launch_mode: "resume",
      starting: orphanDigest,
      start_seed: 1000,
      rounds: 60,
      chunk_count: 10,
      eval_runs: 0,
      eval_start_seed: 0,
      simulations: 4,
    },
    revisions: [orphanRev],
    learnedModels: new Map([[orphanDigest, orphanRev]]),
    experiments: [],
    scheduleLimit: 10,
    observation: { replicaState: "cached_offline", connectionState: "disconnected", applyingSync: false },
  });

  assert.equal(preview.schedule.summarized, true);
  assert.equal(preview.schedule.roundsTotal, 60);
  assert.equal(preview.schedule.returned, 10);
  assert.equal(preview.schedule.omittedRounds, 50);
  assert.deepEqual(preview.schedule.omittedRange, { startRound: 6, endRound: 55 });
  assert.equal(preview.schedule.rounds[0].round, 1);
  assert.deepEqual(preview.schedule.rounds[0].train, { startSeed: 1000, endSeed: 1009, runs: 10 });
  assert.equal(preview.schedule.rounds[0].eval, null);
  assert.equal(preview.schedule.rounds.at(-1).round, 60);
  assert.deepEqual(preview.schedule.rounds.at(-1).train, { startSeed: 1590, endSeed: 1599, runs: 10 });
  assert.deepEqual(preview.workload, {
    trainingRuns: 600,
    heldOutRuns: 0,
    totalRuns: 600,
    simulationsPerDecision: 4,
    rounds: 60,
    runsPerRound: 10,
    evalRunsPerRound: 0,
  });
  assert.equal(preview.seedCoverage.ancestryComplete, false);
  assert.ok(preview.warnings.some((w) => w.code === "INCOMPLETE_ANCESTRY"));
  assert.ok(preview.warnings.some((w) => w.code === "OFFLINE_CACHED_OBSERVATION"));
});
