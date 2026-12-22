import assert from "node:assert/strict";
import { spawn } from "node:child_process";
import { chmod, mkdtemp, readFile, rm, writeFile } from "node:fs/promises";
import { createConnection } from "node:net";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { setTimeout as delay } from "node:timers/promises";
import { parseArgs } from "node:util";
import { MAX_IPC_REQUEST_BYTES, MAX_IPC_RESPONSE_BYTES, statePaths } from "../cli/config.mjs";
import { inviteLifetimeMs, roomAdmission, signInvite } from "../signaling/invite.mjs";
import { attachRelay } from "../signaling/local.mjs";
import { roomName } from "../signaling/room.mjs";
import { pairedEvaluationReport, pairedReportFilename } from "../ui/src/evaluation_pairs.js";
import { waitFor, withChrome } from "./chrome.mjs";
import { loadSwarmAssets, serve } from "./hosting.mjs";
import { buildThreeSeriesFixture } from "./signed_fixture.mjs";

const { values: options } = parseArgs({
  options: {
    headless: { type: "boolean" },
    "skip-build": { type: "boolean" },
    chrome: { type: "string" },
  },
});
if (!options.headless) throw new Error("Run with --headless");

const SPIRE_BIN = join(import.meta.dirname, "../bin/spire");

function runSpire(args) {
  return new Promise((resolve, reject) => {
    const child = spawn(process.execPath, [SPIRE_BIN, ...args], {
      env: process.env,
      stdio: ["ignore", "pipe", "pipe"],
    });
    let stdout = "";
    let stderr = "";
    child.stdout.on("data", (chunk) => { stdout += chunk.toString("utf8"); });
    child.stderr.on("data", (chunk) => { stderr += chunk.toString("utf8"); });
    child.on("error", reject);
    child.on("close", (code) => {
      let json = null;
      try {
        json = JSON.parse(stdout.trim());
      } catch {
        // Leave null if non-JSON.
      }
      resolve({ code, stdout, stderr, json, bytes: Buffer.byteLength(stdout) });
    });
  });
}

function sendRawSocket(socketPath, payload) {
  return new Promise((resolve, reject) => {
    const client = createConnection({ path: socketPath });
    let out = "";
    client.on("error", reject);
    client.on("connect", () => client.write(payload));
    client.on("data", (d) => { out += d.toString("utf8"); });
    client.on("end", () => {
      try {
        resolve(JSON.parse(out.trim()));
      } catch (err) {
        reject(new Error(`Invalid JSON from socket: ${out} (${err.message})`));
      }
    });
  });
}

async function startFixtureServer(assets, pin, port = 0) {
  return await serve(assets, {
    port,
    attach: (server) => attachRelay(server, { adminKey: pin }),
    handleRequest: async (request, response) => {
      const url = new URL(request.url, "http://127.0.0.1");
      const room = roomName(url.pathname);
      if (!room) return false;
      const denied = await roomAdmission(url, room, pin, request.headers.upgrade);
      if (!denied) return false;
      response.writeHead(denied.status, Object.fromEntries(denied.headers.entries()));
      response.end(await denied.text());
      return true;
    },
  });
}

async function stopFixtureServer(service) {
  if (!service) return;
  for (const socket of service.relay.clients) socket.terminate();
  service.relay.close();
  service.server.closeAllConnections();
  await new Promise((resolve) => service.server.close(() => resolve()));
}

async function openPublisher(devtools, origin, room, pin, engineVersion, validInvite, messages) {
  const { browserContextId } = await devtools.call("Target.createBrowserContext");
  const pubUrl = new URL("/control.html", origin);
  pubUrl.searchParams.set("room", room);
  pubUrl.searchParams.set("admin", pin);
  pubUrl.searchParams.set("invite", validInvite);
  const manifestCount = new Set(messages.filter((m) => m.type === "manifest").map((m) => m.id)).size;
  const tab = await devtools.open(pubUrl.href, `(async () => {
    const { LocalStore } = await import("/test-local-store.mjs");
    const store = new LocalStore(${JSON.stringify({ room, publicHex: pin, engineVersion })});
    await store.persist(${JSON.stringify(messages)});
  })()`, { browserContextId });
  await waitFor(
    () => devtools.evaluate(tab.sessionId, `swarmStatus().joined && swarmStatus().experiments.length === ${manifestCount}`),
    "control-only publisher joins private relay with 3-series fixture",
  );
  return {
    tab,
    browserContextId,
    close: async () => {
      await devtools.close(tab).catch(() => {});
      await devtools.call("Target.disposeBrowserContext", { browserContextId }).catch(() => {});
    },
  };
}

async function exportDashboardPairedJson(devtools, origin, room, pin, engineVersion, validInvite, expectedReport) {
  const downloadPath = await mkdtemp(join(tmpdir(), "spire-dash-export-"));
  const { browserContextId } = await devtools.call("Target.createBrowserContext");
  try {
    await devtools.call("Browser.setDownloadBehavior", {
      behavior: "allow",
      downloadPath,
      browserContextId,
    });
    const dashUrl = new URL("/control.html", origin);
    dashUrl.searchParams.set("room", room);
    dashUrl.searchParams.set("admin", pin);
    dashUrl.searchParams.set("invite", validInvite);
    const tab = await devtools.open(dashUrl.href, "", { browserContextId });
    const read = (expr) => devtools.evaluate(tab.sessionId, expr);

    await waitFor(
      () => read("swarmStatus().joined && swarmStatus().experiments.length >= 16"),
      "dashboard peer syncs fixture from publisher",
      45_000,
    );
    await read('document.querySelector("#show-experiments").click()');
    await waitFor(() => read('Boolean(document.querySelector("#chart-ascension"))'), "Ascension selector renders");
    await read(`(() => {
      const sel = document.querySelector("#chart-ascension");
      sel.value = "0";
      sel.dispatchEvent(new Event("change", { bubbles: true }));
    })()`);
    await waitFor(
      () => read('Boolean(document.querySelector(`[data-experiment-series="series-alpha-regression"] [data-compare-rounds], [data-compare-rounds]`))'),
      "Compare rounds button renders on Ascension 0",
    );
    await read(`(() => {
      const scoped = document.querySelector('[data-experiment-series="series-alpha-regression"] [data-compare-rounds]');
      (scoped ?? document.querySelector("[data-compare-rounds]")).click();
    })()`);
    await waitFor(() => read('Boolean(document.querySelector("#paired-evaluation[open]"))'), "Compare rounds dialog opens");

    // Dashboard opens on the latest compatible pair for Alpha (Round 2 vs Round 3).
    await read('document.querySelector("#export-paired-report").click()');
    const exportedPath = join(downloadPath, pairedReportFilename(expectedReport));
    const exported = await waitFor(async () => {
      try {
        return JSON.parse(await readFile(exportedPath, "utf8"));
      } catch (error) {
        if (error.code === "ENOENT") return false;
        throw error;
      }
    }, "dashboard downloads paired evaluation JSON");

    await devtools.close(tab).catch(() => {});
    return exported;
  } finally {
    await devtools.call("Target.disposeBrowserContext", { browserContextId }).catch(() => {});
    await rm(downloadPath, { recursive: true, force: true });
  }
}

const assets = await loadSwarmAssets(options["skip-build"]);
assets.set("/test-local-store.mjs", {
  raw: await readFile(new URL("./local_store.mjs", import.meta.url)),
  type: "text/javascript",
});
const { engine_version: engineVersion } = JSON.parse(assets.get("/engine-version.json").raw.toString("utf8"));
const room = "report-cli-m1";
const fixture = await buildThreeSeriesFixture(room, engineVersion);
const validInvite = await signInvite({ room, exp: Date.now() + inviteLifetimeMs }, fixture.keys.privateKey);
const initialManifestCount = new Set(fixture.messages.filter((m) => m.type === "manifest").map((m) => m.id)).size;

const workDir = await mkdtemp(join("/tmp", "sp-rep-"));
const stateDir = join(workDir, "s1");
const inviteFile = join(workDir, "invite.tok");
const configFile = join(workDir, "observer.json");

let service = await startFixtureServer(assets, fixture.pin, 0);
const fixedPort = service.server.address().port;

try {
  await writeFile(inviteFile, `${validInvite}\n`, { mode: 0o600 });
  await chmod(inviteFile, 0o600);
  await writeFile(
    configFile,
    JSON.stringify({
      origin: service.origin,
      room,
      admin: fixture.pin,
      engineVersion,
      inviteFile,
      ...(options.chrome ? { chrome: options.chrome } : {}),
    }, null, 2),
    { mode: 0o600 },
  );

  const summary = await withChrome(options.chrome, async (devtools) => {
    let publisher = await openPublisher(
      devtools,
      service.origin,
      room,
      fixture.pin,
      engineVersion,
      validInvite,
      fixture.messages,
    );

    try {
      // 1. Start observer daemon & sync from publisher.
      const startRes = await runSpire(["swarm", "start", "--config", configFile, "--state-dir", stateDir, "--json"]);
      assert.equal(startRes.code, 0, `start failed: ${startRes.stdout} ${startRes.stderr}`);
      assert.equal(startRes.stderr, "");

      const synced = await waitFor(async () => {
        const res = await runSpire(["swarm", "status", "--state-dir", stateDir, "--json"]);
        const s = res.json;
        return s?.ok &&
          s.state === "synced_live" &&
          s.coverage.trackedManifests === initialManifestCount &&
          !s.sync.applying
          ? s
          : null;
      }, "observer daemon syncs 3-series fixture", 45_000);
      assert.equal(synced.browser.canSign, false);
      assert.equal(synced.browser.workers, 0);

      // --- Acceptance Check 1: List order & limit, Show per-phase coverage, revisions, missing evidence ---
      const listRes = await runSpire(["experiments", "list", "--limit", "3", "--state-dir", stateDir, "--json"]);
      assert.equal(listRes.code, 0, listRes.stdout);
      assert.equal(listRes.stderr, "");
      assert.ok(listRes.bytes <= MAX_IPC_RESPONSE_BYTES);
      const list = listRes.json;
      assert.equal(list.ok, true);
      assert.equal(list.schemaVersion, 1);
      assert.equal(list.state, "synced_live");
      assert.equal(list.scope.room, room);
      assert.equal(list.scope.admin, fixture.pin);
      assert.equal(list.scope.engineVersion, engineVersion);
      assert.equal(list.totalSeries, 4);
      assert.equal(list.returned, 3);
      assert.equal(list.hasMore, true);
      // Launch order was alpha(1000) < delta(5000) < beta(10000) < gamma(20000),
      // while latest activity order is alpha(55000) > beta(35000) > gamma(25000) > delta(8000).
      assert.deepEqual(
        list.series.map((s) => s.seriesId),
        [fixture.series.alpha, fixture.series.beta, fixture.series.gamma],
      );
      assert.equal(list.series[0].latestActivityAt, 1_700_000_055_000);
      assert.equal(list.series[0].launchedAt, 1_700_000_001_000);
      assert.equal(list.series[0].latestEvaluation.round, 3);
      assert.equal(list.series[0].hasFinalPanel, true);

      // Show Alpha: planned vs observed, distinct train/eval, model revisions, losses, eligible baseline, final panel.
      const showAlphaRes = await runSpire(["experiments", "show", fixture.series.alpha, "--state-dir", stateDir, "--json"]);
      assert.equal(showAlphaRes.code, 0, showAlphaRes.stdout);
      assert.ok(showAlphaRes.bytes <= MAX_IPC_RESPONSE_BYTES);
      const alpha = showAlphaRes.json;
      assert.equal(alpha.ok, true);
      assert.equal(alpha.roundsSummary.planned, 4);
      assert.equal(alpha.roundsSummary.observedCount, 3);
      assert.deepEqual(alpha.roundsSummary.missingRounds, [4]);
      assert.deepEqual(alpha.roundsSummary.completedDevEvalRounds, [1, 2, 3]);
      assert.equal(alpha.eligibleBaseline.baselineRound, 2);
      assert.equal(alpha.eligibleBaseline.comparisonRound, 3);
      assert.equal(alpha.finalPanel.reserved, true);
      assert.equal(alpha.finalPanel.separateFromDevelopment, true);
      assert.equal(alpha.finalPanel.baseline.panel, "final");
      assert.equal(alpha.finalPanel.baseline.evalRole, "baseline");
      assert.equal(alpha.provenance.launchMode, "fresh");
      assert.equal(alpha.provenance.seeds.initSeed, 42);
      // Check distinct train vs eval on Round 3 (lower training loss, worse held-out meanFloors).
      const alphaR2 = alpha.rounds.find((r) => r.round === 2);
      const alphaR3 = alpha.rounds.find((r) => r.round === 3);
      assert.equal(alphaR3.train.inputModelRevision, "2".repeat(64));
      assert.equal(alphaR3.train.trainedModelRevision, "3".repeat(64));
      assert.ok(alphaR3.train.training.tacticalLoss < alphaR2.train.training.tacticalLoss);
      assert.ok(alphaR3.evaluation.summary.meanFloors < alphaR2.evaluation.summary.meanFloors);

      // Show Beta: gap at R2, missing training report & partial eval (3/7) at R3.
      const showBetaRes = await runSpire(["experiments", "show", fixture.series.beta, "--state-dir", stateDir, "--json"]);
      assert.equal(showBetaRes.code, 0);
      const beta = showBetaRes.json;
      assert.deepEqual(beta.roundsSummary.missingRounds, [2, 5]);
      assert.deepEqual(beta.roundsSummary.missingTrainingReportRounds, [3]);
      assert.deepEqual(beta.roundsSummary.inProgressDevEvalRounds, [3]);
      const betaR3 = beta.rounds.find((r) => r.round === 3);
      assert.equal(betaR3.train.trainingReportPresent, false);
      assert.equal(betaR3.evaluation.status, "in_progress");
      assert.equal(betaR3.evaluation.chunksObserved, 3);
      assert.equal(betaR3.evaluation.chunksExpected, 7);

      // Show Gamma: eval_runs=0 explicitly marked not_scheduled, resume provenance.
      const showGammaRes = await runSpire(["experiments", "show", fixture.series.gamma, "--state-dir", stateDir, "--json"]);
      assert.equal(showGammaRes.code, 0);
      const gamma = showGammaRes.json;
      assert.equal(gamma.provenance.launchMode, "resume");
      assert.equal(gamma.provenance.parentModelRevision, "2".repeat(64));
      assert.equal(gamma.rounds[0].evaluation.scheduled, false);
      assert.equal(gamma.rounds[0].evaluation.status, "not_scheduled");
      assert.equal(gamma.rounds[1].train.chunksObserved, 1);
      assert.equal(gamma.rounds[1].train.chunksExpected, 2);

      // --- Acceptance Check 2: Compare CLI vs Dashboard paired JSON export, reversal, seed drill-down, errors ---
      const expectedAlpha23 = pairedEvaluationReport(fixture.alphaEval2, fixture.alphaEval3);
      const dashboardExport = await exportDashboardPairedJson(
        devtools,
        service.origin,
        room,
        fixture.pin,
        engineVersion,
        validInvite,
        expectedAlpha23,
      );
      assert.deepEqual(dashboardExport, expectedAlpha23, "dashboard export matches shared calculation");

      const cmp23Res = await runSpire([
        "rounds", "compare", fixture.series.alpha, "2", "3", "--state-dir", stateDir, "--json",
      ]);
      assert.equal(cmp23Res.code, 0, cmp23Res.stdout);
      assert.ok(cmp23Res.bytes <= MAX_IPC_RESPONSE_BYTES);
      const cmp23 = cmp23Res.json;
      assert.equal(cmp23.ok, true);
      assert.equal(cmp23.direction, "comparison_minus_baseline");
      assert.equal(cmp23.panel, "development");
      assert.deepEqual(cmp23.overall, dashboardExport.overall);
      assert.deepEqual(cmp23.byCharacter, dashboardExport.byCharacter);
      assert.deepEqual(cmp23.metrics, dashboardExport.metrics);
      assert.deepEqual(cmp23.distribution, dashboardExport.distribution);
      assert.deepEqual(cmp23.method, dashboardExport.method);
      assert.equal(cmp23.totalMatchedRows, dashboardExport.rows.length);
      assert.ok(cmp23.overall.meanDelta < 0, "R2->R3 must show negative paired delta (regression)");

      // Seed drill-down (matched & unmatched) must NOT alter aggregate stats.
      const cmpSeedRes = await runSpire([
        "rounds", "compare", fixture.series.alpha, "2", "3", "--seed", "1000000", "--state-dir", stateDir, "--json",
      ]);
      assert.equal(cmpSeedRes.code, 0);
      assert.deepEqual(cmpSeedRes.json.overall, dashboardExport.overall);
      assert.equal(cmpSeedRes.json.seedLookup.matched, true);
      assert.deepEqual(cmpSeedRes.json.seedLookup.row, dashboardExport.rows[0]);

      const cmpMissingSeedRes = await runSpire([
        "rounds", "compare", fixture.series.alpha, "2", "3", "--seed", "9999999", "--state-dir", stateDir, "--json",
      ]);
      assert.equal(cmpMissingSeedRes.code, 0);
      assert.deepEqual(cmpMissingSeedRes.json.overall, dashboardExport.overall);
      assert.equal(cmpMissingSeedRes.json.seedLookup.matched, false);
      assert.equal(cmpMissingSeedRes.json.seedLookup.row, null);

      // Reversal (3 -> 2).
      const cmp32Res = await runSpire([
        "rounds", "compare", fixture.series.alpha, "3", "2", "--state-dir", stateDir, "--json",
      ]);
      assert.equal(cmp32Res.code, 0);
      assert.equal(cmp32Res.json.overall.meanDelta, -cmp23.overall.meanDelta);
      assert.equal(cmp32Res.json.overall.caps.baseline, cmp23.overall.caps.comparison);
      assert.equal(cmp32Res.json.overall.caps.comparison, cmp23.overall.caps.baseline);

      // Incompatible, partial, missing, final-panel exclusion.
      const incompatRes = await runSpire([
        "rounds", "compare", fixture.series.beta, "1", "4", "--state-dir", stateDir, "--json",
      ]);
      assert.equal(incompatRes.code, 1);
      assert.equal(incompatRes.json.error.code, "INCOMPATIBLE_EVALUATIONS");

      const partialRes = await runSpire([
        "rounds", "compare", fixture.series.beta, "1", "3", "--state-dir", stateDir, "--json",
      ]);
      assert.equal(partialRes.code, 1);
      assert.equal(partialRes.json.error.code, "INCOMPLETE_EVALUATION");

      const missingRes = await runSpire([
        "rounds", "compare", fixture.series.beta, "1", "2", "--state-dir", stateDir, "--json",
      ]);
      assert.equal(missingRes.code, 1);
      assert.equal(missingRes.json.error.code, "ROUND_NOT_FOUND");

      // Final panel round 4 on Alpha must NOT be treated as development round 4.
      const finalExcludedRes = await runSpire([
        "rounds", "compare", fixture.series.alpha, "2", "4", "--state-dir", stateDir, "--json",
      ]);
      assert.equal(finalExcludedRes.code, 1);
      assert.equal(finalExcludedRes.json.error.code, "ROUND_NOT_FOUND");

      // IPC hardening on reporting socket.
      const paths = statePaths(stateDir);
      const rawReplicaAttempt = await sendRawSocket(paths.socketPath, `${JSON.stringify({ version: 1, action: "replica" })}\n`);
      assert.equal(rawReplicaAttempt.ok, false);
      assert.equal(rawReplicaAttempt.error.code, "BAD_REQUEST");
      const badParams = await sendRawSocket(
        paths.socketPath,
        `${JSON.stringify({ version: 1, action: "experiments.list", params: { bogus: true } })}\n`,
      );
      assert.equal(badParams.ok, false);
      assert.equal(badParams.error.code, "BAD_REQUEST");
      const oversized = await sendRawSocket(paths.socketPath, `${"x".repeat(MAX_IPC_REQUEST_BYTES + 32)}\n`);
      assert.equal(oversized.ok, false);
      assert.equal(oversized.error.code, "PAYLOAD_TOO_LARGE");

      // Allow control-sw.js to settle before offline restart.
      await delay(500);

      // --- Acceptance Check 3: Offline restart (cached_offline), then reconnect + new round updates list order ---
      await runSpire(["swarm", "stop", "--state-dir", stateDir, "--json"]);
      await publisher.close();
      publisher = null;
      await stopFixtureServer(service);
      service = null;

      const offlineStart = await runSpire(["swarm", "start", "--config", configFile, "--state-dir", stateDir, "--json"]);
      assert.equal(offlineStart.code, 0, `offline start failed: ${offlineStart.stdout}`);
      await waitFor(async () => {
        const st = await runSpire(["swarm", "status", "--state-dir", stateDir, "--json"]);
        return st.json?.state === "cached_offline" && st.json?.coverage?.trackedManifests === initialManifestCount
          ? st.json
          : null;
      }, "offline restart restores cached replica", 30_000);

      const offlineList = await runSpire(["experiments", "list", "--limit", "3", "--state-dir", stateDir, "--json"]);
      assert.equal(offlineList.code, 0);
      assert.equal(offlineList.json.state, "cached_offline");
      assert.equal(offlineList.json.connection.relayAdmitted, false);
      assert.equal(offlineList.json.connection.readyPeerCount, 0);
      assert.deepEqual(offlineList.json.series, list.series, "offline list evidence & order must match online report");

      const offlineCmp = await runSpire([
        "rounds", "compare", fixture.series.alpha, "2", "3", "--state-dir", stateDir, "--json",
      ]);
      assert.equal(offlineCmp.code, 0);
      assert.equal(offlineCmp.json.state, "cached_offline");
      assert.deepEqual(offlineCmp.json.overall, cmp23.overall);
      assert.deepEqual(offlineCmp.json.byCharacter, cmp23.byCharacter);

      // Reconnect with a newly published Round 2 on series-delta-older (latestActivityAt = 1_700_000_090_000).
      service = await startFixtureServer(assets, fixture.pin, fixedPort);
      const deltaUpdate = await fixture.buildDeltaRound2Update();
      publisher = await openPublisher(
        devtools,
        service.origin,
        room,
        fixture.pin,
        engineVersion,
        validInvite,
        [...fixture.messages, ...deltaUpdate],
      );

      const reconnectRes = await runSpire(["swarm", "reconnect", "--state-dir", stateDir, "--json"]);
      assert.equal(reconnectRes.code, 0, reconnectRes.stdout);

      const updatedList = await waitFor(async () => {
        const res = await runSpire(["experiments", "list", "--limit", "3", "--state-dir", stateDir, "--json"]);
        return res.json?.ok &&
          res.json.state === "synced_live" &&
          res.json.series[0]?.seriesId === fixture.series.delta
          ? res.json
          : null;
      }, "reconnect observes new round and updates list order", 45_000);

      assert.deepEqual(
        updatedList.series.map((s) => s.seriesId),
        [fixture.series.delta, fixture.series.alpha, fixture.series.beta],
      );
      assert.equal(updatedList.series[0].latestActivityAt, 1_700_000_090_000);
      assert.equal(updatedList.series[0].latestEvaluation.round, 2);

      const deltaShow = await runSpire(["experiments", "show", fixture.series.delta, "--state-dir", stateDir, "--json"]);
      assert.equal(deltaShow.code, 0);
      assert.deepEqual(deltaShow.json.roundsSummary.completedDevEvalRounds, [1, 2]);
      assert.equal(deltaShow.json.eligibleBaseline.baselineRound, 1);
      assert.equal(deltaShow.json.eligibleBaseline.comparisonRound, 2);

      const finalStatus = await runSpire(["swarm", "status", "--state-dir", stateDir, "--json"]);
      assert.equal(finalStatus.json.browser.canSign, false);
      assert.equal(finalStatus.json.browser.workers, 0);

      await runSpire(["swarm", "stop", "--state-dir", stateDir, "--json"]);

      return {
        verified: true,
        room,
        engineVersion,
        seriesOrderInitial: list.series.map((s) => s.seriesId),
        seriesOrderAfterNewRound: updatedList.series.map((s) => s.seriesId),
        alphaR2vsR3MeanDelta: cmp23.overall.meanDelta,
        alphaR2vsR3Ci: cmp23.overall.confidenceInterval,
        alphaR2vsR3Caps: cmp23.overall.caps,
        dashboardExportMatched: true,
        offlineCacheMatched: true,
      };
    } finally {
      await runSpire(["swarm", "stop", "--state-dir", stateDir, "--json"]).catch(() => {});
      if (publisher) await publisher.close();
    }
  });

  console.log(JSON.stringify(summary, null, 2));
} finally {
  await stopFixtureServer(service);
  await rm(workDir, { recursive: true, force: true });
}
