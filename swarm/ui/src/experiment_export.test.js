import { otpControlVm } from "../../web/otp_bridge.mjs";
import assert from "node:assert/strict";
import test from "node:test";
import { signAdmin } from "../../web/protocol.mjs";
import { comparisonJson, comparisonMarkdown, experimentExport, experimentMarkdown } from "./experiment_export.js";

const run = {
  manifest: {
    id: "round-2", workload: "campaign_self_play", start_seed: 101,
    chunk_count: 2, chunk_size: 1, model_revision: "model",
  },
  lifecycle: { status: "active", revision: 0 },
  results: [0, 1].map((chunk_index) => ({
    chunk_index, peer_id: "worker",
    summary: {
      count: 1, wins: chunk_index, losses: 1 - chunk_index, truncated: 0, hp: 8, decisions: 250,
      act_ii: 1 - chunk_index, act_iii: 1 - chunk_index, total_floors: 30 + 2 * chunk_index,
      combats: 10, combat_wins: 8, combat_hp: 75, combat_deck_size: 150, card_claims: 6, card_skips: 2,
    },
  })),
  training: { strategic_epochs: [[1.2], [0.825]], epochs: [[0.5], [-0.125]] },
  elapsedSeconds: 2.5,
};

test("Full-Run Self-Play exports campaign metrics and timed throughput after the live rate decays", () => {
  const data = experimentExport(run, []);
  assert.equal(data.status, "Complete");
  assert.equal(data.aggregate.simsPerSec, 0.8);
  assert.equal(data.aggregate.elapsedSeconds, 2.5);
  assert.equal(data.aggregate.combatWinPercent, 80);
  assert.equal(data.aggregate.strategicLoss, 0.825);
  assert.equal(data.aggregate.tacticalLoss, -0.125);
  const lines = experimentMarkdown(data).split("\n");
  for (const line of [
    "- Mean Floors: 31.0", "- Act II %: 50.0%", "- Act III %: 50.0%",
    "- Combat Win %: 80.0%", "- Mean Combat HP: 7.5", "- Mean Deck Size: 15.0",
    "- Strategic loss: 0.8250", "- Tactical loss: -0.1250",
    "- Elapsed seconds: 2.5", "- Elapsed sims/s: 0.800",
  ]) assert.ok(lines.includes(line), line);
  assert.match(experimentMarkdown(experimentExport({ ...run, elapsedSeconds: 100 }, [])),
    /^- Elapsed sims\/s: 0\.0200$/m);
});

test("Full-Run Self-Play uses empty values when observations are unavailable", () => {
  const data = experimentExport({ ...run, results: [], training: undefined, elapsedSeconds: null }, []);
  for (const key of [
    "meanFloors", "actIIPercent", "actIIIPercent", "combatWinPercent", "meanCombatHp", "meanDeckSize",
    "strategicLoss", "tacticalLoss", "elapsedSeconds", "simsPerSec",
  ]) assert.equal(data.aggregate[key], null, key);
  assert.match(experimentMarkdown(data), /^- Elapsed sims\/s: —$/m);
});

test("comparison exports preserve workload, Ascension, and every row, escaping Markdown labels", () => {
  const row = {
    seriesId: "series-one", label: "A | B <C> *test*",
    config: { width: 24, layers: 2, heads: 4, learningRate: 0.003, simulations: 6, evalRuns: 8, evalStartSeed: 1_000_000 },
    roundsCompleted: 1, roundsTotal: 2, runsCompleted: 10, runsTotal: 20, elapsedSeconds: 90,
    evalRound: 1, evalMetrics: { meanFloors: 10.125, actIIPercent: 75, actIIIPercent: 25, winPercent: 12.5 },
    losses: [["Strategic loss", -0.125], ["Tactical loss", 0.5]], status: "Active",
  };
  const data = {
    workload: "campaign_self_play", ascension: 6,
    rows: [row, { ...row, seriesId: "series-two", label: "Pending", evalMetrics: null, losses: [], status: "Eval queued" }],
  };
  assert.deepEqual(JSON.parse(comparisonJson(data)), data);
  const markdown = comparisonMarkdown(data);
  assert.equal(markdown.split("\n").filter((line) => line.startsWith("|")).length, 4);
  for (const text of [
    "Full-Run Self-Play · Ascension 6", "A \\| B &lt;C&gt; \\*test\\*<br>series-one",
    "24×2×4<br>lr 0.003 · 6 sims<br>Eval seeds 1000000–1000007", "1/2 rounds<br>10/20 runs",
    "1.5 min", "Mean Floors 10.1<br>Act II 75.0% · Act III 25.0%<br>Win 12.5%",
    "Strategic loss -0.1250<br>Tactical loss 0.5000", "Pending<br>series-two", "| — | — | Eval queued |",
  ]) assert.ok(markdown.includes(text), text);
});

test("historical exports explicitly mark unavailable provenance fields", () => {
  const data = experimentExport(run, []);
  assert.equal(data.provenance.launchMode, "unavailable");
  assert.equal(data.provenance.parentModelRevision, "unavailable");
  assert.equal(data.provenance.optimizerState, "unavailable");
  assert.equal(data.provenance.seeds.initSeed, "unavailable");
  assert.equal(data.provenance.engine.version, "unavailable");
  assert.equal(data.provenance.engine.rustWasmSha256, "unavailable");
  assert.equal(data.provenance.trainer.revision, "unavailable");
  assert.equal(data.provenance.trainer.pinned, false);
  const markdown = experimentMarkdown(data);
  assert.match(markdown, /- Launch mode: unavailable/);
  assert.match(markdown, /- Optimizer state: unavailable/);
  assert.match(markdown, /- Parent checkpoint: unavailable/);
  assert.match(markdown, /- Initialization seed: unavailable/);
});

test("fresh and resumed exports survive persistence reload and series extension", async () => {
  const { privateKey } = await crypto.subtle.generateKey("Ed25519", true, ["sign", "verify"]);
  const engineVersion = "e".repeat(64);
  const rustWasmSha256 = "f".repeat(64);
  const freshInitModel = "1".repeat(64);
  const trainedParent = "2".repeat(64);
  const childAfterRound1 = "3".repeat(64);

  const freshManifest = await signAdmin(otpControlVm, "manifest", {
    id: "fresh:1", series_id: "fresh", round: 1, rounds: 1, phase: "train",
    workload: "campaign_self_play", start_seed: 101, chunk_size: 1, chunk_count: 4,
    engine_version: engineVersion, model_revision: freshInitModel, simulations: 8,
    ascension: 2, width: 16, heads: 2, layers: 1, learning_rate: 0.003,
    eval_runs: 4, eval_start_seed: 1_000_000, character: "ironclad",
    strategic_replay_rounds: 1, tactical_replay_rounds: 3,
    launch_mode: "fresh", optimizer_state: "fresh", init_seed: 777,
  }, "experiments", privateKey);

  const resumedManifest = await signAdmin(otpControlVm, "manifest", {
    id: "resumed:1", series_id: "resumed", round: 1, rounds: 1, phase: "train",
    workload: "campaign_self_play", start_seed: 201, chunk_size: 1, chunk_count: 4,
    engine_version: engineVersion, model_revision: trainedParent, simulations: 8,
    ascension: 2, width: 16, heads: 2, layers: 1, learning_rate: 0.003,
    eval_runs: 4, eval_start_seed: 1_000_000, character: "ironclad",
    strategic_replay_rounds: 1, tactical_replay_rounds: 3,
    launch_mode: "resume", optimizer_state: "restored", parent_model_revision: trainedParent,
  }, "experiments", privateKey);

  // Simulate persistence reload via wire encode/decode (same path LocalStore uses).
  const reloadedFresh = {
    manifest: JSON.parse(JSON.stringify(freshManifest)),
    lifecycle: { status: "active", revision: 0 },
    results: [],
    training: { model_revision: trainedParent, epochs: [[0.5], [0.4]], strategic_epochs: [[0.2]] },
  };
  const reloadedResumed = {
    manifest: JSON.parse(JSON.stringify(resumedManifest)),
    lifecycle: { status: "active", revision: 0 },
    results: [],
    training: { model_revision: childAfterRound1, epochs: [[0.3], [0.2]], strategic_epochs: [[0.1]] },
  };

  // Extend the resumed series by 1 round after reload.
  const extendedRaw = {
    ...reloadedResumed.manifest,
    id: "resumed:2",
    round: 2,
    rounds: 2,
    start_seed: 205,
    model_revision: childAfterRound1,
  };
  const extendedSigned = await signAdmin(otpControlVm, "manifest", extendedRaw, "experiments", privateKey);
  const reloadedExtended = {
    manifest: JSON.parse(JSON.stringify(extendedSigned)),
    lifecycle: { status: "active", revision: 0 },
    results: [],
  };

  const allExperiments = [reloadedFresh, reloadedResumed, reloadedExtended];
  const runtime = { engineVersion, rustWasmSha256 };
  const heldOutCoverage = {
    fresh: { status: "disjoint", ancestryComplete: true, ancestorRanges: [], overlaps: [], missing: [] },
    resumed: { status: "disjoint", ancestryComplete: true, ancestorRanges: [{ seriesId: "fresh", upToRound: 1, start: 101, end: 104 }], overlaps: [], missing: [] },
    extended: { status: "disjoint", ancestryComplete: true, ancestorRanges: [{ seriesId: "fresh", upToRound: 1, start: 101, end: 104 }], overlaps: [], missing: [] },
  };

  const freshExport = experimentExport(reloadedFresh, [], { experiments: allExperiments, runtime, heldOutCoverage });
  assert.equal(freshExport.provenance.launchMode, "fresh");
  assert.equal(freshExport.provenance.optimizerState, "fresh");
  assert.equal(freshExport.provenance.parentModelRevision, null);
  assert.equal(freshExport.provenance.seeds.initSeed, 777);
  assert.equal(freshExport.provenance.seeds.trainingStartSeed, 101);
  assert.equal(freshExport.provenance.heldOutCoverage.status, "disjoint");
  assert.equal(freshExport.provenance.character, "ironclad");
  assert.equal(freshExport.provenance.ascension, 2);
  assert.equal(freshExport.provenance.search.simulations, 8);
  assert.equal(freshExport.provenance.engine.version, engineVersion);
  assert.equal(freshExport.provenance.engine.rustWasmSha256, rustWasmSha256);

  const resumedExport = experimentExport(reloadedResumed, [], { experiments: allExperiments, runtime, heldOutCoverage });
  assert.equal(resumedExport.provenance.launchMode, "resume");
  assert.equal(resumedExport.provenance.optimizerState, "restored");
  assert.equal(resumedExport.provenance.parentModelRevision, trainedParent);
  assert.equal(resumedExport.provenance.startingModelRevision, trainedParent);
  assert.equal(resumedExport.provenance.seeds.initSeed, null);
  assert.equal(resumedExport.provenance.heldOutCoverage.status, "disjoint");
  assert.deepEqual(resumedExport.provenance.heldOutCoverage.ancestorRanges, [
    { seriesId: "fresh", upToRound: 1, start: 101, end: 104 },
  ]);

  const extendedExport = experimentExport(reloadedExtended, [], { experiments: allExperiments, runtime, heldOutCoverage });
  assert.equal(extendedExport.provenance.launchMode, "resume");
  assert.equal(extendedExport.provenance.optimizerState, "restored");
  assert.equal(extendedExport.provenance.parentModelRevision, trainedParent);
  assert.equal(extendedExport.provenance.initialModelRevision, trainedParent);
  assert.equal(extendedExport.provenance.startingModelRevision, childAfterRound1);
  assert.equal(extendedExport.provenance.seeds.trainingStartSeed, 201);
  assert.equal(extendedExport.provenance.seeds.roundStartSeed, 205);
  assert.equal(extendedExport.provenance.heldOutCoverage.status, "disjoint");
});
