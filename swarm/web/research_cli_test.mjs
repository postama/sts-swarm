import assert from "node:assert/strict";
import { chmod, mkdtemp, readFile, rm, writeFile } from "node:fs/promises";
import { join } from "node:path";
import { inviteLifetimeMs, signInvite } from "../signaling/invite.mjs";
import { mountAlternateEngine, waitFor, withChrome } from "./chrome.mjs";
import { loadSwarmAssets } from "./hosting.mjs";
import { headlessOptions, runSpire, startFixtureServer, stopFixtureServer } from "./test/cli_harness.mjs";
import { buildResearchFixture } from "./test/research_fixture.mjs";

const options = headlessOptions();

const workDir = await mkdtemp(join("/tmp", "sp-res-"));
const stateDir1 = join(workDir, "s1");
const stateDir2 = join(workDir, "s2");
const archiveDir = join(workDir, "archive");
const inviteFile1 = join(workDir, "inv1.tok");
const configFile1 = join(workDir, "obs1.json");
const configFile2 = join(workDir, "obs2.json");
const inputFile = join(workDir, "inv-input.json");

let service1 = null;
let service2 = null;

try {
  const assets1 = await loadSwarmAssets(Boolean(options["skip-build"]));
  assets1.set("/test-local-store.mjs", {
    raw: await readFile(new URL("./local_store.mjs", import.meta.url)),
    type: "text/javascript",
  });
  const { engine_version: engineVersion } = JSON.parse(assets1.get("/engine-version.json").raw.toString("utf8"));
  const otherEngineVersion = engineVersion.startsWith("0") ? `1${engineVersion.slice(1)}` : `0${engineVersion.slice(1)}`;

  const fixture = await buildResearchFixture("research-room", engineVersion, {
    seriesId: "series-research-archive",
    label: "research-fixture",
    evalStartSeed: 2000,
  });
  const validInvite = await signInvite({ room: fixture.room, exp: Date.now() + inviteLifetimeMs }, fixture.keys.privateKey);
  service1 = await startFixtureServer(assets1, fixture.pin);

  await writeFile(inviteFile1, `${validInvite}\n`, { mode: 0o600 });
  await chmod(inviteFile1, 0o600);
  await writeFile(
    configFile1,
    JSON.stringify({
      origin: service1.origin,
      room: fixture.room,
      admin: fixture.pin,
      engineVersion,
      inviteFile: inviteFile1,
      ...(options.chrome ? { chrome: options.chrome } : {}),
    }),
    { mode: 0o600 },
  );

  let compareEvidenceId = null;
  let availableReplayEvidenceId = null;
  let missingReplayEvidenceId = null;
  let savedCompareReport = null;

  await withChrome(options.chrome, async (devtools) => {
    const { browserContextId } = await devtools.call("Target.createBrowserContext");
    const pubUrl = new URL("/control.html", service1.origin);
    pubUrl.searchParams.set("room", fixture.room);
    pubUrl.searchParams.set("admin", fixture.pin);
    pubUrl.searchParams.set("invite", validInvite);

    const publisher = await devtools.open(
      pubUrl.href,
      `(async () => {
        const { LocalStore } = await import("/test-local-store.mjs");
        const store = new LocalStore(${JSON.stringify({ room: fixture.room, publicHex: fixture.pin, engineVersion })});
        await store.persist(${JSON.stringify(fixture.messages)});
        for (const b of ${JSON.stringify(fixture.blobs)}) {
          const bytes = Uint8Array.fromBase64(b.base64);
          await store.putBlob(bytes);
        }
      })()`,
      { browserContextId },
    );

    await waitFor(
      () => devtools.evaluate(publisher.sessionId, `swarmStatus().joined && swarmStatus().experiments.length === ${fixture.manifestCount}`),
      "fixture publisher joins relay with all manifests",
    );

    // Start observer daemon and wait for sync
    const startRes = await runSpire(["swarm", "start", "--config", configFile1, "--state-dir", stateDir1, "--json"]);
    assert.equal(startRes.code, 0, startRes.stderr || startRes.stdout);

    await waitFor(async () => {
      const st = await runSpire(["swarm", "status", "--state-dir", stateDir1, "--json"]);
      return st.code === 0 && st.json?.coverage?.trackedManifests === fixture.manifestCount && st.json?.connection?.readyPeerCount >= 1;
    }, "observer daemon syncs all fixture manifests", 30_000);

    // 1. Create investigation record via CLI (--input JSON)
    await writeFile(inputFile, JSON.stringify({
      id: "inv-e2e-01",
      title: "Round 1 -> Round 2 held-out evaluation investigation",
      hypothesis: "Round 2 training changes Act 1 combat outcomes relative to Round 1 baseline.",
      controls: "Disjoint held-out seeds 2000..2003, simulations=2, Ascension 0, 16x1x2.",
      primaryMetric: "Paired held-out mean floor delta (comparison - baseline) with 95% Student-t CI",
      workloadBudget: { maxRounds: 2, maxRunsPerRound: 5, maxTotalRuns: 10 },
      configuration: { learningRate: 0.003, simulations: 2, width: 16, layers: 1, heads: 2 },
      expectedScope: { room: fixture.room, admin: fixture.pin, engineVersion },
    }), "utf8");

    const createRes = await runSpire(["research", "create", "--input", inputFile, "--archive-dir", archiveDir, "--json"]);
    assert.equal(createRes.code, 0, createRes.stderr || createRes.stdout);
    assert.equal(createRes.json.record.id, "inv-e2e-01");
    assert.equal(createRes.json.record.revisions.code.source, "cli_checkout");

    // 2. Capture paired comparison (with capped + uncapped outcomes)
    const capCompare = await runSpire([
      "research", "capture", "inv-e2e-01", "compare", fixture.seriesId, "1", "2",
      "--label", "r1-vs-r2-heldout",
      "--state-dir", stateDir1,
      "--archive-dir", archiveDir,
      "--json",
    ]);
    assert.equal(capCompare.code, 0, capCompare.stderr || capCompare.stdout);
    compareEvidenceId = capCompare.json.reference.evidenceId;
    assert.equal(capCompare.json.reference.preservation.status, "preserved");
    assert.equal(capCompare.json.reference.summary.caps.baseline, 1);
    assert.equal(capCompare.json.reference.summary.caps.comparison, 0);
    assert.equal(capCompare.json.reference.summary.matchedPairs, 4);
    assert.ok(capCompare.json.reference.capturedAt >= capCompare.json.reference.observedAt);

    // 3. Capture training behavior report
    const capBehavior = await runSpire([
      "research", "capture", "inv-e2e-01", "behavior", fixture.seriesId,
      "--from-round", "1", "--to-round", "2",
      "--state-dir", stateDir1,
      "--archive-dir", archiveDir,
      "--json",
    ]);
    assert.equal(capBehavior.code, 0, capBehavior.stderr || capBehavior.stdout);
    assert.equal(capBehavior.json.reference.kind, "behavior");
    assert.equal(capBehavior.json.reference.summary.loadedRollupRoundCount, 2);

    // 4. Capture available replay window (seed 2000)
    const capReplayAvail = await runSpire([
      "research", "capture", "inv-e2e-01", "replay", fixture.seriesId, "2",
      "--seed", "2000", "--phase", "eval", "--window-size", "10",
      "--label", "seed-2000-opening",
      "--state-dir", stateDir1,
      "--archive-dir", archiveDir,
      "--json",
    ]);
    assert.equal(capReplayAvail.code, 0, capReplayAvail.stderr || capReplayAvail.stdout);
    availableReplayEvidenceId = capReplayAvail.json.reference.evidenceId;
    assert.equal(capReplayAvail.json.reference.preservation.status, "preserved");
    assert.equal(capReplayAvail.json.reference.summary.evidenceStatus, "available");
    assert.ok(capReplayAvail.json.reference.summary.returnedSteps > 0);

    // 5. Capture known missing recording (seed 2001, blob intentionally omitted)
    const capReplayMissing = await runSpire([
      "research", "capture", "inv-e2e-01", "replay", fixture.seriesId, "2",
      "--seed", "2001", "--phase", "eval", "--timeout-ms", "4000",
      "--label", "seed-2001-missing",
      "--state-dir", stateDir1,
      "--archive-dir", archiveDir,
      "--json",
    ]);
    assert.equal(capReplayMissing.code, 0, capReplayMissing.stderr || capReplayMissing.stdout);
    missingReplayEvidenceId = capReplayMissing.json.reference.evidenceId;
    assert.equal(capReplayMissing.json.reference.preservation.status, "unavailable");
    assert.equal(capReplayMissing.json.reference.preservation.unavailableRecordings.length, 1);
    assert.equal(capReplayMissing.json.reference.preservation.unavailableRecordings[0].seed, 2001);

    // 6. Attempt mismatched-scope capture -> must fail with SCOPE_MISMATCH
    const badScope = await runSpire([
      "research", "capture", "inv-e2e-01", "behavior", fixture.seriesId,
      "--expected-engine-version", otherEngineVersion,
      "--state-dir", stateDir1,
      "--archive-dir", archiveDir,
      "--json",
    ]);
    assert.equal(badScope.code, 1);
    assert.equal(badScope.json.error.code, "SCOPE_MISMATCH");

    // 7. Update investigation with observations, conclusion, and next question
    const updateRes = await runSpire([
      "research", "update", "inv-e2e-01",
      "--status", "completed",
      "--observation", "Captured R1->R2 paired comparison (including 1 capped baseline seed), behavior rollups, available replay window for seed 2000, and labeled missing recording for seed 2001.",
      "--conclusion", "Paired comparison and preserved replay window archived cleanly; seed 2001 recording was unavailable.",
      "--next-question", "Does increasing simulations to 4 reduce variance across Act 1 seeds?",
      "--archive-dir", archiveDir,
      "--json",
    ]);
    assert.equal(updateRes.code, 0, updateRes.stderr || updateRes.stdout);
    assert.deepEqual(updateRes.json.record.provenance.resolvedSeriesIds, [fixture.seriesId]);
    assert.ok(updateRes.json.record.provenance.resolvedModelRevisions.includes(fixture.model1Digest));
    assert.ok(updateRes.json.record.provenance.resolvedModelRevisions.includes(fixture.model2Digest));
    assert.deepEqual(updateRes.json.record.provenance.resolvedEngineVersions, [engineVersion]);

    // Save the live compare report for offline equality check
    const showCmp = await runSpire([
      "research", "show", "inv-e2e-01", "--evidence-id", compareEvidenceId, "--archive-dir", archiveDir, "--json",
    ]);
    assert.equal(showCmp.code, 0);
    savedCompareReport = showCmp.json.evidence.payload.report;

    // Stop daemon and close publisher
    const stopRes = await runSpire(["swarm", "stop", "--state-dir", stateDir1, "--json"]);
    assert.equal(stopRes.code, 0);
    await devtools.close(publisher).catch(() => {});
    await devtools.call("Target.disposeBrowserContext", { browserContextId }).catch(() => {});
  });

  // Stop fixture server AND delete the entire live state/profile directory!
  await stopFixtureServer(service1);
  service1 = null;
  await rm(stateDir1, { recursive: true, force: true });

  // --- OFFLINE VERIFICATION (zero live daemon, socket, profile, browser, or simulator) ---
  const listOffline = await runSpire(["research", "list", "--archive-dir", archiveDir, "--json"]);
  assert.equal(listOffline.code, 0);
  assert.equal(listOffline.json.total, 1);
  assert.equal(listOffline.json.investigations[0].id, "inv-e2e-01");
  assert.equal(listOffline.json.investigations[0].evidenceCount, 4);

  const showOffline = await runSpire(["research", "show", "inv-e2e-01", "--archive-dir", archiveDir, "--json"]);
  assert.equal(showOffline.code, 0);
  assert.equal(showOffline.json.record.status, "completed");
  assert.equal(showOffline.json.record.evidence.length, 4);

  // Preserved replay window still exists offline
  const showAvailReplay = await runSpire([
    "research", "show", "inv-e2e-01", "--evidence-id", availableReplayEvidenceId, "--archive-dir", archiveDir, "--json",
  ]);
  assert.equal(showAvailReplay.code, 0);
  assert.equal(showAvailReplay.json.evidence.preservation.status, "preserved");
  assert.ok(showAvailReplay.json.evidence.payload.report.window.items.length > 0);

  // Unavailable recording is explicitly labeled offline
  const showMissingReplay = await runSpire([
    "research", "show", "inv-e2e-01", "--evidence-id", missingReplayEvidenceId, "--archive-dir", archiveDir, "--json",
  ]);
  assert.equal(showMissingReplay.code, 0);
  assert.equal(showMissingReplay.json.evidence.preservation.status, "unavailable");
  assert.equal(showMissingReplay.json.evidence.preservation.unavailableRecordings[0].seed, 2001);
  assert.equal(showMissingReplay.json.evidence.payload.report.window, null);

  // Reproduce paired comparison completely offline and verify exact equality to saved aggregate
  const reproOffline = await runSpire(["research", "reproduce", "inv-e2e-01", "--archive-dir", archiveDir, "--json"]);
  assert.equal(reproOffline.code, 0, reproOffline.stderr || reproOffline.stdout);
  assert.equal(reproOffline.json.offline, true);
  assert.equal(reproOffline.json.verified, true);
  assert.deepEqual(reproOffline.json.overall, savedCompareReport.overall);
  assert.deepEqual(reproOffline.json.byCharacter, savedCompareReport.byCharacter);
  assert.deepEqual(reproOffline.json.metrics, savedCompareReport.metrics);
  assert.deepEqual(reproOffline.json.distribution, savedCompareReport.distribution);
  assert.equal(reproOffline.json.overall.caps.baseline, 1);
  assert.equal(reproOffline.json.overall.caps.comparison, 0);
  assert.equal(reproOffline.json.scope.engineVersion, engineVersion);

  // --- OTHER-ENGINE ISOLATION TEST ---
  // Start a second daemon pinned to otherEngineVersion on an empty profile; verify archive reads leave its replica empty!
  const assets2 = new Map(assets1);
  const rawEngineJson = JSON.parse(assets1.get("/engine-version.json").raw.toString("utf8"));
  assets2.set("/engine-version.json", {
    raw: Buffer.from(JSON.stringify({ ...rawEngineJson, engine_version: otherEngineVersion }), "utf8"),
    type: "application/json",
  });
  mountAlternateEngine(assets2, engineVersion, otherEngineVersion);
  service2 = await startFixtureServer(assets2, fixture.pin);
  const invite2 = await signInvite({ room: "other-engine-room", exp: Date.now() + inviteLifetimeMs }, fixture.keys.privateKey);
  const inviteFile2 = join(workDir, "inv2.tok");
  await writeFile(inviteFile2, `${invite2}\n`, { mode: 0o600 });
  await chmod(inviteFile2, 0o600);
  await writeFile(
    configFile2,
    JSON.stringify({
      origin: service2.origin,
      room: "other-engine-room",
      admin: fixture.pin,
      engineVersion: otherEngineVersion,
      inviteFile: inviteFile2,
      ...(options.chrome ? { chrome: options.chrome } : {}),
    }),
    { mode: 0o600 },
  );

  const start2 = await runSpire(["swarm", "start", "--config", configFile2, "--state-dir", stateDir2, "--json"]);
  assert.equal(start2.code, 0, start2.stderr || start2.stdout);

  try {
    // Read & reproduce prior-engine archive while other-engine daemon is running
    const reproWhileOtherRunning = await runSpire(["research", "reproduce", "inv-e2e-01", "--archive-dir", archiveDir, "--json"]);
    assert.equal(reproWhileOtherRunning.code, 0);
    assert.equal(reproWhileOtherRunning.json.verified, true);
    assert.equal(reproWhileOtherRunning.json.scope.engineVersion, engineVersion);

    // Confirm other-engine daemon's replica stayed empty and strictly scoped to otherEngineVersion
    const status2 = await runSpire(["swarm", "status", "--state-dir", stateDir2, "--json"]);
    assert.equal(status2.code, 0);
    assert.equal(status2.json.scope.engineVersion, otherEngineVersion);
    assert.equal(status2.json.coverage.trackedManifests, 0);

    const list2 = await runSpire(["experiments", "list", "--state-dir", stateDir2, "--json"]);
    assert.equal(list2.code, 0);
    assert.equal(list2.json.totalSeries, 0);
    assert.equal(list2.json.scope.engineVersion, otherEngineVersion);
  } finally {
    await runSpire(["swarm", "stop", "--state-dir", stateDir2, "--json"]).catch(() => {});
  }

  console.log("research_cli_test.mjs: all end-to-end archive, offline reproduction, and engine-isolation checks passed.");
} finally {
  await runSpire(["swarm", "stop", "--state-dir", stateDir1, "--json"]).catch(() => {});
  await runSpire(["swarm", "stop", "--state-dir", stateDir2, "--json"]).catch(() => {});
  await stopFixtureServer(service1);
  await stopFixtureServer(service2);
  await rm(workDir, { recursive: true, force: true });
}
