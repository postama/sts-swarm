import assert from "node:assert/strict";
import { spawn } from "node:child_process";
import { chmod, mkdir, mkdtemp, readFile, readdir, rm, unlink, writeFile } from "node:fs/promises";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { test } from "node:test";
import {
  buildRoundsCompareInputsReport,
  buildRoundsCompareReport,
} from "../ui/src/observer_reports.js";
import {
  attachImmutableEvidence,
  createInvestigation,
  listInvestigations,
  readEvidence,
  readInvestigation,
  updateInvestigation,
} from "./research_store.mjs";
import {
  captureAnalyzeEvidence,
  captureBehaviorEvidence,
  captureCompareEvidence,
  captureReplayEvidence,
  reproduceComparisonOffline,
} from "./research_capture.mjs";

const ENGINE_A = "e".repeat(64);
const ENGINE_B = "f".repeat(64);
const ADMIN_A = "a".repeat(64);
const MODEL_1 = "1".repeat(64);
const MODEL_2 = "2".repeat(64);

const SCOPE_A = {
  origin: "http://127.0.0.1:8787",
  room: "main",
  admin: ADMIN_A,
  engineVersion: ENGINE_A,
  expectedEngineVersion: ENGINE_A,
};

function makeSummary(total_floors, { capped = false, win = false } = {}) {
  return {
    count: 1,
    wins: win ? 1 : 0,
    losses: win || capped ? 0 : 1,
    truncated: capped ? 1 : 0,
    hp: win || capped ? 25 : 0,
    decisions: 30 + total_floors * 5,
    act_ii: Number(total_floors >= 8),
    act_iii: Number(total_floors >= 14),
    total_floors,
    combats: total_floors,
    combat_wins: Math.max(0, total_floors - 1),
    combat_hp: total_floors * 8,
    combat_deck_size: total_floors * 11,
    card_claims: total_floors,
    card_skips: 1,
  };
}

function makeEvalEntry(seriesId, round, floors, { capped = [], model = MODEL_1, engine = ENGINE_A } = {}) {
  const capSet = new Set(capped);
  const manifest = {
    id: `${seriesId}:r${round}:eval`,
    series_id: seriesId,
    round,
    rounds: 4,
    phase: "eval",
    eval_panel: "development",
    workload: "campaign_self_play",
    character: "all",
    ascension: 0,
    simulations: 4,
    width: 16,
    heads: 2,
    layers: 1,
    learning_rate: 0.003,
    start_seed: 1_000_000,
    eval_start_seed: 1_000_000,
    eval_runs: floors.length,
    chunk_count: floors.length,
    chunk_size: 1,
    model_revision: model,
    engine_version: engine,
    created_at: 1_700_000_000_000 + round * 10_000,
    signature: `sig-${seriesId}-r${round}`,
  };
  const results = floors.map((f, chunk_index) => ({
    manifest_id: manifest.id,
    chunk_index,
    peer_id: "peer-1",
    digest: `${round}${String(chunk_index).padStart(63, "0")}`,
    summary: makeSummary(f, { capped: capSet.has(chunk_index), win: !capSet.has(chunk_index) && f >= 16 }),
  }));
  return { manifest, lifecycle: { status: "active", revision: 0 }, results, training: null };
}

test("create, incremental update, list, show, provenance, and forbidden secret rejection", async () => {
  const archiveDir = await mkdtemp(join(tmpdir(), "spire-arch-unit-"));
  try {
    const created = await createInvestigation(archiveDir, {
      id: "inv-lr-test",
      title: "Lower learning rate ablation",
      hypothesis: "Halving LR reduces late-round regression on Act 1 elites.",
      controls: "Same seed population, simulations=4, architecture 16x1x2.",
      primaryMetric: "Paired held-out mean floor delta (comparison - baseline)",
      workloadBudget: { maxRounds: 4, maxTotalRuns: 64 },
      configuration: { learningRate: 0.0015 },
    });

    assert.equal(created.record.version, 1);
    assert.equal(created.record.id, "inv-lr-test");
    assert.equal(created.record.status, "planned");
    assert.equal(created.record.revisions.code.source, "cli_checkout");
    assert.match(created.record.revisions.code.label, /CLI git checkout/i);
    assert.ok(created.record.provenance.missing.includes("engineVersion"));
    assert.ok(created.record.provenance.missing.includes("linkedSeries"));

    // Incremental update after run
    const updated = await updateInvestigation(archiveDir, "inv-lr-test", {
      status: "completed",
      engineVersion: ENGINE_A,
      linkedSeries: [{ seriesId: "series-alpha", rounds: [2, 3], modelRevisions: [MODEL_1, MODEL_2] }],
      observation: "Round 3 dropped 1.5 floors on Act 1 elites.",
      conclusion: "Hypothesis rejected; LR 0.0015 did not prevent regression.",
      nextQuestion: "Does increasing tactical replay rounds stabilize Act 1?",
    });
    assert.equal(updated.record.status, "completed");
    assert.equal(updated.record.observations.length, 1);
    assert.deepEqual(updated.record.provenance.resolvedSeriesIds, ["series-alpha"]);
    assert.deepEqual(updated.record.provenance.resolvedModelRevisions, [MODEL_1, MODEL_2]);
    assert.deepEqual(updated.record.provenance.resolvedEngineVersions, [ENGINE_A]);
    assert.deepEqual(updated.record.provenance.missing, []);

    const listed = await listInvestigations(archiveDir);
    assert.equal(listed.total, 1);
    assert.equal(listed.investigations[0].id, "inv-lr-test");
    assert.equal(listed.investigations[0].hasConclusion, true);

    // Credentials and controller state are rejected
    await assert.rejects(
      () => createInvestigation(archiveDir, { title: "bad", configuration: { privateKey: "00".repeat(48) } }),
      (err) => err.code === "FORBIDDEN_ARCHIVE_FIELD",
    );
    await assert.rejects(
      () => updateInvestigation(archiveDir, "inv-lr-test", { configuration: { invite: "secret-token" } }),
      (err) => err.code === "FORBIDDEN_ARCHIVE_FIELD",
    );
  } finally {
    await rm(archiveDir, { recursive: true, force: true });
  }
});

test("capture compare (multi-page with caps), behavior, replay (available & missing), analyze, and offline reproduction", async () => {
  const archiveDir = await mkdtemp(join(tmpdir(), "spire-arch-cap-"));
  try {
    // 115 seeds (> 100 per page) to exercise multi-page rounds.compare_inputs capture!
    const floors1 = Array.from({ length: 115 }, (_, i) => 5 + (i % 7));
    const floors2 = Array.from({ length: 115 }, (_, i) => 4 + ((i * 2) % 8));
    const eval1 = makeEvalEntry("series-cap", 1, floors1, { capped: [3, 55, 110], model: MODEL_1 });
    const eval2 = makeEvalEntry("series-cap", 2, floors2, { capped: [55, 99], model: MODEL_2 });
    const replica = { experiments: [eval1, eval2] };

    await createInvestigation(archiveDir, {
      id: "inv-cap",
      title: "Paired eval with caps",
      hypothesis: "Round 2 improves mean floors.",
      expectedScope: { room: "main", admin: ADMIN_A, engineVersion: ENGINE_A },
    });

    const observedAt = 1_700_000_500_000;
    const capturedAt = 1_700_000_600_000;

    const mockIpc = async (action, params) => {
      if (action === "rounds.compare") {
        const res = buildRoundsCompareReport(replica, params);
        return { ok: true, observedAt, scope: SCOPE_A, ...res.report };
      }
      if (action === "rounds.compare_inputs") {
        const res = await buildRoundsCompareInputsReport(replica, params);
        return { ok: true, observedAt: observedAt + 10, scope: SCOPE_A, ...res.report };
      }
      if (action === "experiments.behavior") {
        return {
          ok: true,
          observedAt,
          scope: SCOPE_A,
          seriesId: params.seriesId,
          label: "cap-series",
          character: "all",
          filters: { fromRound: 1, toRound: 2 },
          behaviorCoverage: {
            requestedRoundCount: 2,
            loadedRollupRoundCount: 2,
            unavailableRollupRounds: [],
            invalidRollupRounds: [],
            missingRollupDigestRounds: [],
            missingTrainingReportRounds: [],
          },
          mix: { runs: 16, meanFloors: 7.5, winRate: 0.25 },
          rounds: [{ round: 1 }, { round: 2 }],
          tables: { cards: { rows: [] }, relics: { rows: [] }, runEnders: { rows: [] } },
        };
      }
      if (action === "rounds.replay") {
        if (params.seed === 1_000_000) {
          return {
            ok: true,
            observedAt,
            scope: SCOPE_A,
            manifestId: eval2.manifest.id,
            seriesId: params.seriesId,
            round: params.round,
            phase: "eval",
            chunkIndex: 0,
            seed: params.seed,
            digest: eval2.results[0].digest,
            character: "ironclad",
            engineVersion: ENGINE_A,
            modelRevision: MODEL_2,
            outcome: "lost",
            floors: 4,
            capped: false,
            evidenceStatus: "available",
            evidenceReason: null,
            window: {
              cursor: 0,
              returned: 2,
              totalSteps: 12,
              items: [{ cursor: 0, label: "Enter combat" }, { cursor: 1, label: "Play Strike" }],
            },
          };
        }
        return {
          ok: true,
          observedAt,
          scope: SCOPE_A,
          manifestId: eval2.manifest.id,
          seriesId: params.seriesId,
          round: params.round,
          phase: "eval",
          chunkIndex: 1,
          seed: params.seed,
          digest: eval2.results[1].digest,
          character: "silent",
          engineVersion: ENGINE_A,
          modelRevision: MODEL_2,
          outcome: "lost",
          floors: 6,
          capped: false,
          evidenceStatus: "outside_retention",
          evidenceReason: "Recording digest is outside the browser's retained replay window.",
          window: null,
        };
      }
      if (action === "rounds.analyze") {
        const cmp = buildRoundsCompareReport(replica, params);
        return {
          ok: true,
          observedAt,
          scope: SCOPE_A,
          ...cmp.report,
          replayCoverage: { requestedPairs: 2, analyzedPairs: 1 },
          selectedPairDetails: [
            { seed: 1_000_000, character: "ironclad", status: "analyzed", reason: null },
            { seed: 1_000_001, character: "silent", status: "outside_retention", reason: "Pruned" },
          ],
          findings: [],
          opportunities: [],
          findingsPagination: { total: 0, returned: 0 },
          opportunitiesPagination: { total: 0, returned: 0 },
          responseBounds: { truncatedByByteBudget: false },
        };
      }
      throw new Error(`Unexpected action ${action}`);
    };

    const capCmp = await captureCompareEvidence({
      archiveDir,
      investigationId: "inv-cap",
      ipcRequest: mockIpc,
      params: { seriesId: "series-cap", baselineRound: 1, comparisonRound: 2 },
      now: () => capturedAt,
    });
    assert.equal(capCmp.reference.kind, "compare");
    assert.equal(capCmp.reference.capturedAt, capturedAt);
    assert.equal(capCmp.reference.observedAt, observedAt);
    assert.equal(capCmp.evidence.payload.recomputationInputs.pagesFetched, 2);
    assert.equal(capCmp.reference.summary.caps.baseline, 3);
    assert.equal(capCmp.reference.summary.caps.comparison, 2);
    assert.equal(capCmp.reference.summary.caps.both, 1);

    const capBeh = await captureBehaviorEvidence({
      archiveDir,
      investigationId: "inv-cap",
      ipcRequest: mockIpc,
      params: { seriesId: "series-cap", fromRound: 1, toRound: 2 },
      now: () => capturedAt + 1,
    });
    assert.equal(capBeh.reference.preservation.status, "preserved");

    const capReplayAvail = await captureReplayEvidence({
      archiveDir,
      investigationId: "inv-cap",
      ipcRequest: mockIpc,
      params: { seriesId: "series-cap", round: 2, seed: 1_000_000, phase: "eval" },
      now: () => capturedAt + 2,
    });
    assert.equal(capReplayAvail.reference.preservation.status, "preserved");
    assert.equal(capReplayAvail.reference.preservation.unavailableRecordings.length, 0);

    const capReplayMissing = await captureReplayEvidence({
      archiveDir,
      investigationId: "inv-cap",
      ipcRequest: mockIpc,
      params: { seriesId: "series-cap", round: 2, seed: 1_000_001, phase: "eval" },
      now: () => capturedAt + 3,
    });
    assert.equal(capReplayMissing.reference.preservation.status, "unavailable");
    assert.equal(capReplayMissing.reference.preservation.unavailableRecordings.length, 1);
    assert.equal(capReplayMissing.reference.preservation.unavailableRecordings[0].status, "outside_retention");

    const capAnalyze = await captureAnalyzeEvidence({
      archiveDir,
      investigationId: "inv-cap",
      ipcRequest: mockIpc,
      params: { seriesId: "series-cap", baselineRound: 1, comparisonRound: 2 },
      now: () => capturedAt + 4,
    });
    assert.equal(capAnalyze.reference.preservation.status, "partial");
    assert.equal(capAnalyze.reference.preservation.unavailableRecordings.length, 1);

    // Offline reproduction with zero IPC/daemon
    const repro = await reproduceComparisonOffline(archiveDir, "inv-cap");
    assert.equal(repro.ok, true);
    assert.equal(repro.offline, true);
    assert.equal(repro.verified, true);
    assert.equal(repro.matchedPairs, 115);
    assert.equal(repro.overall.caps.baseline, 3);
    assert.equal(repro.overall.caps.comparison, 2);
    assert.equal(repro.overall.caps.both, 1);
    assert.equal(repro.scope.engineVersion, ENGINE_A);

    // Mismatched scope capture is rejected without writing to archive
    await assert.rejects(
      () => captureBehaviorEvidence({
        archiveDir,
        investigationId: "inv-cap",
        ipcRequest: async () => ({
          ok: true,
          observedAt,
          scope: { ...SCOPE_A, engineVersion: ENGINE_B, expectedEngineVersion: ENGINE_B },
          seriesId: "series-other",
        }),
        params: { seriesId: "series-other" },
      }),
      (err) => err.code === "SCOPE_MISMATCH",
    );

    // Mixed observation across rounds.compare_inputs pages is rejected
    let pageCalls = 0;
    await assert.rejects(
      () => captureCompareEvidence({
        archiveDir,
        investigationId: "inv-cap",
        ipcRequest: async (action, params) => {
          if (action === "rounds.compare") return mockIpc(action, params);
          pageCalls += 1;
          const res = await mockIpc(action, params);
          if (pageCalls === 2) {
            return { ...res, observationFingerprint: "9".repeat(64) };
          }
          return res;
        },
        params: { seriesId: "series-cap", baselineRound: 1, comparisonRound: 2 },
      }),
      (err) => err.code === "MIXED_OBSERVATION",
    );
  } finally {
    await rm(archiveDir, { recursive: true, force: true });
  }
});

test("malformed/incomplete archives and tampered evidence are rejected explicitly", async () => {
  const archiveDir = await mkdtemp(join(tmpdir(), "spire-arch-corrupt-"));
  try {
    await createInvestigation(archiveDir, { id: "inv-good", title: "Healthy" });
    const attached = await attachImmutableEvidence(archiveDir, "inv-good", {
      kind: "replay",
      scope: { origin: "http://127.0.0.1:8787", room: "main", admin: ADMIN_A, engineVersion: ENGINE_A },
      preservation: { status: "preserved", preservedArtifacts: [], unavailableRecordings: [], liveReplayDependencies: [] },
      payload: { report: { seed: 42 } },
    });

    // Add a malformed investigation directory alongside the healthy one
    const badDir = join(archiveDir, "investigations", "inv-bad");
    await mkdir(badDir, { recursive: true });
    await writeFile(join(badDir, "record.json"), "{not-json", "utf8");

    const listed = await listInvestigations(archiveDir);
    assert.equal(listed.total, 1);
    assert.equal(listed.investigations[0].id, "inv-good");
    assert.equal(listed.malformed.length, 1);
    assert.equal(listed.malformed[0].id, "inv-bad");
    assert.equal(listed.malformed[0].code, "ARCHIVE_CORRUPT");

    // Tampering with an evidence file triggers SHA-256 failure
    const evPath = attached.paths.evidencePath(attached.reference.evidenceId);
    await writeFile(evPath, JSON.stringify({ tampered: true }), "utf8");
    await assert.rejects(
      () => readEvidence(archiveDir, "inv-good", attached.reference.evidenceId),
      (err) => err.code === "ARCHIVE_CORRUPT" && /SHA-256/.test(err.message),
    );

    // Deleting a referenced evidence file triggers ARCHIVE_INCOMPLETE
    await unlink(evPath);
    await assert.rejects(
      () => readInvestigation(archiveDir, "inv-good"),
      (err) => err.code === "ARCHIVE_INCOMPLETE",
    );
  } finally {
    await rm(archiveDir, { recursive: true, force: true });
  }
});

test("immutable evidence collisions preserve the existing file and report EVIDENCE_EXISTS", async () => {
  const archiveDir = await mkdtemp(join(tmpdir(), "spire-immutable-collision-"));
  try {
    const { paths } = await createInvestigation(archiveDir, { id: "collision-case" });
    const evidencePath = paths.evidencePath("ev-collision");
    await writeFile(evidencePath, "original evidence");
    await assert.rejects(
      attachImmutableEvidence(archiveDir, "collision-case", {
        evidenceId: "ev-collision",
        kind: "analyze",
        scope: SCOPE_A,
        preservation: {},
        payload: { result: true },
      }),
      (error) => error.code === "EVIDENCE_EXISTS",
    );
    assert.equal(await readFile(evidencePath, "utf8"), "original evidence");
    assert.deepEqual(await readdir(paths.evidenceDir), ["ev-collision.json"]);
  } finally {
    await rm(archiveDir, { recursive: true, force: true });
  }
});

test("concurrent evidence attachments preserve all attachments with zero dangling references", async () => {
  const archiveDir = await mkdtemp(join(tmpdir(), "spire-arch-conc-"));
  try {
    await createInvestigation(archiveDir, { id: "inv-conc", title: "Concurrency test" });
    const tasks = Array.from({ length: 8 }, (_, idx) =>
      attachImmutableEvidence(archiveDir, "inv-conc", {
        evidenceId: `ev-replay-conc-${idx}`,
        kind: "replay",
        scope: { origin: "http://127.0.0.1:8787", room: "main", admin: ADMIN_A, engineVersion: ENGINE_A },
        preservation: { status: "preserved", preservedArtifacts: ["run_summary"], unavailableRecordings: [], liveReplayDependencies: [] },
        summary: { seriesId: "series-conc", seed: 100 + idx },
        payload: { report: { seed: 100 + idx } },
      }));

    await Promise.all(tasks);
    const { record } = await readInvestigation(archiveDir, "inv-conc", { verifyEvidenceFiles: true });
    assert.equal(record.evidence.length, 8);
    for (let idx = 0; idx < 8; idx += 1) {
      const ev = await readEvidence(archiveDir, "inv-conc", `ev-replay-conc-${idx}`);
      assert.equal(ev.evidence.payload.report.seed, 100 + idx);
    }
  } finally {
    await rm(archiveDir, { recursive: true, force: true });
  }
});

test("spire research CLI subcommands work offline without a daemon", async () => {
  const spireBin = join(import.meta.dirname, "../bin/spire");
  const runSpire = (args) => new Promise((resolve, reject) => {
    const child = spawn(process.execPath, [spireBin, ...args], {
      env: process.env,
      stdio: ["ignore", "pipe", "pipe"],
    });
    let stdout = "";
    let stderr = "";
    child.stdout.on("data", (d) => { stdout += d.toString("utf8"); });
    child.stderr.on("data", (d) => { stderr += d.toString("utf8"); });
    child.on("error", reject);
    child.on("close", (code) => {
      let json = null;
      try { json = JSON.parse(stdout.trim()); } catch {}
      resolve({ code, stdout, stderr, json });
    });
  });

  const archiveDir = await mkdtemp(join(tmpdir(), "spire-arch-cli-"));
  try {
    const created = await runSpire([
      "research", "create",
      "--id", "inv-cli-1",
      "--title", "CLI offline smoke",
      "--hypothesis", "Test CLI archive creation",
      "--primary-metric", "Mean floors",
      "--archive-dir", archiveDir,
      "--json",
    ]);
    assert.equal(created.code, 0, created.stderr || created.stdout);
    assert.equal(created.json.ok, true);
    assert.equal(created.json.record.id, "inv-cli-1");
    assert.equal(created.json.record.revisions.code.source, "cli_checkout");

    const updated = await runSpire([
      "research", "update", "inv-cli-1",
      "--status", "active",
      "--observation", "Baseline recorded",
      "--archive-dir", archiveDir,
      "--json",
    ]);
    assert.equal(updated.code, 0);
    assert.equal(updated.json.record.status, "active");
    assert.equal(updated.json.record.observations.length, 1);

    const listed = await runSpire(["research", "list", "--archive-dir", archiveDir, "--json"]);
    assert.equal(listed.code, 0);
    assert.equal(listed.json.total, 1);
    assert.equal(listed.json.investigations[0].id, "inv-cli-1");

    const shown = await runSpire(["research", "show", "inv-cli-1", "--archive-dir", archiveDir, "--json"]);
    assert.equal(shown.code, 0);
    assert.equal(shown.json.record.hypothesis, "Test CLI archive creation");

    const reproMissing = await runSpire(["research", "reproduce", "inv-cli-1", "--archive-dir", archiveDir, "--json"]);
    assert.equal(reproMissing.code, 1);
    assert.equal(reproMissing.json.error.code, "EVIDENCE_NOT_FOUND");
  } finally {
    await rm(archiveDir, { recursive: true, force: true });
  }
});

test("archive scope race: concurrent expectedScope update during capture rejects without linking or orphaned evidence", async () => {
  const archiveDir = await mkdtemp(join(tmpdir(), "spire-arch-race-"));
  const ENGINE_C = "c".repeat(64);
  try {
    // Investigation starts without a pinned engineVersion (or pinned to ENGINE_B)
    await createInvestigation(archiveDir, {
      id: "inv-race-1",
      title: "Concurrent scope update race",
      expectedScope: { room: "main", admin: ADMIN_A },
    });

    const eval1 = makeEvalEntry("series-race", 1, [6, 8, 10], { model: MODEL_1, engine: ENGINE_B });
    const eval2 = makeEvalEntry("series-race", 2, [7, 9, 11], { model: MODEL_2, engine: ENGINE_B });
    const replica = { experiments: [eval1, eval2] };
    const scopeB = {
      origin: "http://127.0.0.1:8787",
      room: "main",
      admin: ADMIN_A,
      engineVersion: ENGINE_B,
      expectedEngineVersion: ENGINE_B,
    };

    let updatedConcurrently = false;
    await assert.rejects(
      () => captureCompareEvidence({
        archiveDir,
        investigationId: "inv-race-1",
        ipcRequest: async (action, params) => {
          if (action === "rounds.compare") {
            const res = buildRoundsCompareReport(replica, params);
            return { ok: true, observedAt: 1_700_000_500_000, scope: scopeB, ...res.report };
          }
          if (action === "rounds.compare_inputs") {
            // Simulate concurrent update pinning expectedScope to ENGINE_C after capture read record.expectedScope!
            if (!updatedConcurrently) {
              updatedConcurrently = true;
              await updateInvestigation(archiveDir, "inv-race-1", {
                expectedScope: { room: "main", admin: ADMIN_A, engineVersion: ENGINE_C },
              });
            }
            const res = await buildRoundsCompareInputsReport(replica, params);
            return { ok: true, observedAt: 1_700_000_500_010, scope: scopeB, ...res.report };
          }
          throw new Error(`Unexpected action ${action}`);
        },
        params: { seriesId: "series-race", baselineRound: 1, comparisonRound: 2 },
      }),
      (err) => err.code === "SCOPE_MISMATCH",
    );

    const { record, paths } = await readInvestigation(archiveDir, "inv-race-1");
    assert.equal(record.expectedScope.engineVersion, ENGINE_C);
    assert.equal(record.evidence.length, 0, "rejected capture must not link evidence");
    const evidenceFiles = await readdir(paths.evidenceDir);
    assert.deepEqual(evidenceFiles, [], "rejected capture must leave no orphaned evidence files");
  } finally {
    await rm(archiveDir, { recursive: true, force: true });
  }
});

test("archive scope consistency: editing expectedScope conflicts with already-attached evidence and fails cleanly", async () => {
  const archiveDir = await mkdtemp(join(tmpdir(), "spire-arch-scope-edit-"));
  const ENGINE_C = "c".repeat(64);
  try {
    await createInvestigation(archiveDir, {
      id: "inv-race-2",
      title: "Scope edit after attachment",
      expectedScope: { room: "main", admin: ADMIN_A },
    });

    const eval1 = makeEvalEntry("series-edit", 1, [6, 8, 10], { model: MODEL_1, engine: ENGINE_B });
    const eval2 = makeEvalEntry("series-edit", 2, [7, 9, 11], { model: MODEL_2, engine: ENGINE_B });
    const replica = { experiments: [eval1, eval2] };
    const scopeB = {
      origin: "http://127.0.0.1:8787",
      room: "main",
      admin: ADMIN_A,
      engineVersion: ENGINE_B,
      expectedEngineVersion: ENGINE_B,
    };

    const captured = await captureCompareEvidence({
      archiveDir,
      investigationId: "inv-race-2",
      ipcRequest: async (action, params) => {
        if (action === "rounds.compare") {
          const res = buildRoundsCompareReport(replica, params);
          return { ok: true, observedAt: 1_700_000_500_000, scope: scopeB, ...res.report };
        }
        if (action === "rounds.compare_inputs") {
          const res = await buildRoundsCompareInputsReport(replica, params);
          return { ok: true, observedAt: 1_700_000_500_010, scope: scopeB, ...res.report };
        }
        throw new Error(`Unexpected action ${action}`);
      },
      params: { seriesId: "series-edit", baselineRound: 1, comparisonRound: 2 },
    });
    assert.equal(captured.record.evidence.length, 1);

    // Conflicting engineVersion update must fail cleanly and leave expectedScope unchanged
    await assert.rejects(
      () => updateInvestigation(archiveDir, "inv-race-2", {
        expectedScope: { room: "main", admin: ADMIN_A, engineVersion: ENGINE_C },
      }),
      (err) => err.code === "SCOPE_MISMATCH" && Array.isArray(err.details?.conflicts) && err.details.conflicts.length === 1,
    );

    const afterReject = await readInvestigation(archiveDir, "inv-race-2");
    assert.equal(afterReject.record.expectedScope.engineVersion, undefined);
    assert.equal(afterReject.record.evidence.length, 1);

    // Compatible expectedScope update (pinning to ENGINE_B) succeeds
    const pinned = await updateInvestigation(archiveDir, "inv-race-2", {
      expectedScope: { room: "main", admin: ADMIN_A, engineVersion: ENGINE_B },
    });
    assert.equal(pinned.record.expectedScope.engineVersion, ENGINE_B);

    // Offline reproduction remains intact and readable
    const repro = await reproduceComparisonOffline(archiveDir, "inv-race-2");
    assert.equal(repro.ok, true);
    assert.equal(repro.verified, true);
    assert.equal(repro.scope.engineVersion, ENGINE_B);
  } finally {
    await rm(archiveDir, { recursive: true, force: true });
  }
});
