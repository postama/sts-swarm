import assert from "node:assert/strict";
import { spawn } from "node:child_process";
import { chmod, mkdtemp, readFile, rm, writeFile } from "node:fs/promises";
import { join } from "node:path";
import { parseArgs } from "node:util";
import { MAX_IPC_RESPONSE_BYTES } from "../cli/config.mjs";
import { toManifestLaunchConfig, validateLaunchConfigObject } from "../cli/launch_config.mjs";
import { inviteLifetimeMs, roomAdmission, signInvite } from "../signaling/invite.mjs";
import { attachRelay } from "../signaling/local.mjs";
import { roomName } from "../signaling/room.mjs";
import { prepareLaunchManifest } from "../ui/src/experiment_launch.js";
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

const assets = await loadSwarmAssets(options["skip-build"]);
assets.set("/test-local-store.mjs", {
  raw: await readFile(new URL("./local_store.mjs", import.meta.url)),
  type: "text/javascript",
});
const { engine_version: engineVersion } = JSON.parse(assets.get("/engine-version.json").raw.toString("utf8"));
const room = "preview-cli-02a";
const fixture = await buildThreeSeriesFixture(room, engineVersion);
const validInvite = await signInvite({ room, exp: Date.now() + inviteLifetimeMs }, fixture.keys.privateKey);
const initialManifestCount = new Set(fixture.messages.filter((m) => m.type === "manifest").map((m) => m.id)).size;

const workDir = await mkdtemp(join("/tmp", "sp-prev-"));
const stateDir = join(workDir, "s1");
const inviteFile = join(workDir, "invite.tok");
const observerConfigFile = join(workDir, "observer.json");

let service = await startFixtureServer(assets, fixture.pin, 0);
const fixedPort = service.server.address().port;

async function writeLaunchJson(name, obj) {
  const file = join(workDir, `${name}.json`);
  await writeFile(file, JSON.stringify(obj, null, 2));
  return file;
}

try {
  await writeFile(inviteFile, `${validInvite}\n`, { mode: 0o600 });
  await chmod(inviteFile, 0o600);
  await writeFile(
    observerConfigFile,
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

  await withChrome(options.chrome, async (devtools) => {
    const { browserContextId } = await devtools.call("Target.createBrowserContext");
    const pubUrl = new URL("/control.html", service.origin);
    pubUrl.searchParams.set("room", room);
    pubUrl.searchParams.set("admin", fixture.pin);
    pubUrl.searchParams.set("invite", validInvite);

    // Instrument publisher to detect any blob_request or admin message sent by observer during preview.
    const tab = await devtools.open(pubUrl.href, `(async () => {
      window.__pubReceivedBlobRequests = [];
      const { LocalStore } = await import("/test-local-store.mjs");
      const store = new LocalStore(${JSON.stringify({ room, publicHex: fixture.pin, engineVersion })});
      await store.persist(${JSON.stringify(fixture.messages)});
    })()`, {
      browserContextId,
      init: `(() => {
        window.__pubReceivedTypes = [];
        const add = EventTarget.prototype.addEventListener;
        EventTarget.prototype.addEventListener = function (type, listener, opts) {
          if (type === "message" && this instanceof RTCDataChannel && typeof listener === "function") {
            const wrapped = function (ev) {
              if (typeof ev.data === "string") {
                try {
                  const msg = JSON.parse(ev.data);
                  if (msg?.type) window.__pubReceivedTypes.push(msg.type);
                } catch {}
              }
              return listener.call(this, ev);
            };
            return add.call(this, type, wrapped, opts);
          }
          return add.call(this, type, listener, opts);
        };
      })()`,
    });

    await waitFor(
      () => devtools.evaluate(tab.sessionId, `swarmStatus().joined && swarmStatus().experiments.length === ${initialManifestCount}`),
      "fixture publisher joins private relay",
    );

    try {
      // 1. Start observer daemon and sync fixture.
      const startRes = await runSpire(["swarm", "start", "--config", observerConfigFile, "--state-dir", stateDir, "--json"]);
      assert.equal(startRes.code, 0, startRes.stdout);

      const synced = await waitFor(async () => {
        const res = await runSpire(["swarm", "status", "--state-dir", stateDir, "--json"]);
        const s = res.json;
        return s?.ok &&
          s.state === "synced_live" &&
          s.coverage.trackedManifests === initialManifestCount &&
          !s.sync.applying
          ? s
          : null;
      }, "observer syncs fixture for preview", 45_000);
      assert.equal(synced.browser.canSign, false);
      assert.equal(synced.browser.workers, 0);

      // Fetch snapshot from publisher to compare parity with prepareLaunchManifest.
      const pubSnapshot = await devtools.evaluate(tab.sessionId, "swarmStatus()");
      const pubRevisions = pubSnapshot.learnedModels;
      const pubLearnedMap = new Map(pubRevisions.map((r) => [r.digest, r]));
      const pubExperiments = pubSnapshot.experiments;
      const receivedBefore = await devtools.evaluate(tab.sessionId, "window.__pubReceivedTypes.length");

      // 2. Fresh preview through CLI and verify parity with prepareLaunchManifest.
      const freshInput = {
        launchMode: "fresh",
        initSeed: 4242,
        startSeed: 500,
        rounds: 4,
        runsPerRound: 6,
        evalRuns: 4,
        evalStartSeed: 2_000_000,
        simulations: 8,
        learningRate: 0.002,
        width: 24,
        layers: 2,
        heads: 4,
        character: "defect",
        ascension: 1,
        label: "fresh-cli-preview",
      };
      const freshFile = await writeLaunchJson("fresh", freshInput);
      const freshRes = await runSpire(["experiments", "preview", "--config", freshFile, "--state-dir", stateDir, "--json"]);
      assert.equal(freshRes.code, 0, freshRes.stdout);
      assert.equal(freshRes.stderr, "");
      assert.ok(freshRes.bytes <= MAX_IPC_RESPONSE_BYTES);
      const freshJson = freshRes.json;
      assert.equal(freshJson.ok, true);
      assert.equal(freshJson.state, "synced_live");
      assert.equal(freshJson.scope.room, room);
      assert.equal(freshJson.scope.admin, fixture.pin);
      assert.equal(freshJson.scope.engineVersion, engineVersion);

      let freshCreatedBlobs = 0;
      const freshDashManifest = await prepareLaunchManifest({
        config: toManifestLaunchConfig(validateLaunchConfigObject(freshInput)),
        id: "dash-fresh",
        engineVersion,
        revisions: pubRevisions,
        learnedModels: pubLearnedMap,
        experiments: pubExperiments,
        createFreshCheckpoint: async () => { freshCreatedBlobs += 1; return "1".repeat(64); },
        loadLearnedCheckpoint: () => { throw new Error("unexpected"); },
      });
      assert.equal(freshCreatedBlobs, 1);

      const fp = freshJson.preview;
      assert.equal(fp.valid, true);
      assert.equal(fp.published, false);
      assert.equal(fp.publishAuthorized, false);
      assert.equal(fp.revalidationRequired, true);
      assert.equal(fp.seriesId, null);
      assert.equal(fp.modelRevision, null);
      assert.equal(fp.resolved.launchMode, freshDashManifest.launch_mode);
      assert.equal(fp.resolved.optimizerState, freshDashManifest.optimizer_state);
      assert.equal(fp.resolved.initSeed, freshDashManifest.init_seed);
      assert.equal(fp.resolved.character, freshDashManifest.character);
      assert.equal(fp.resolved.ascension, freshDashManifest.ascension);
      assert.deepEqual(fp.resolved.architecture, {
        width: freshDashManifest.width,
        layers: freshDashManifest.layers,
        heads: freshDashManifest.heads,
      });
      assert.equal(fp.resolved.learningRate, freshDashManifest.learning_rate);
      assert.equal(fp.resolved.simulations, freshDashManifest.simulations);
      assert.deepEqual(fp.workload, {
        trainingRuns: 24,
        heldOutRuns: 16,
        totalRuns: 40,
        simulationsPerDecision: 8,
        rounds: 4,
        runsPerRound: 6,
        evalRunsPerRound: 4,
      });
      assert.deepEqual(fp.schedule.trainingRange, { start: 500, end: 523 });
      assert.deepEqual(fp.schedule.heldOutRange, { start: 2_000_000, end: 2_000_003 });
      assert.equal(fp.schedule.rounds.length, 4);
      assert.equal(fp.seedCoverage.status, "disjoint");

      // 3. Resume ("latest") preview through CLI and verify parity with prepareLaunchManifest.
      const resumeInput = {
        launchMode: "resume",
        starting: "latest",
        startSeed: 900,
        rounds: 3,
        runsPerRound: 4,
        evalRuns: 4,
        evalStartSeed: 3_000_000,
        simulations: 4,
        character: "all",
        ascension: 0,
      };
      const resumeFile = await writeLaunchJson("resume-latest", resumeInput);
      const resumeRes = await runSpire(["experiments", "preview", "--config", resumeFile, "--state-dir", stateDir, "--json"]);
      assert.equal(resumeRes.code, 0, resumeRes.stdout);
      const rp = resumeRes.json.preview;

      let loadedTarget = null;
      const resumeDashManifest = await prepareLaunchManifest({
        config: toManifestLaunchConfig(validateLaunchConfigObject(resumeInput)),
        id: "dash-resume",
        engineVersion,
        revisions: pubRevisions,
        learnedModels: pubLearnedMap,
        experiments: pubExperiments,
        createFreshCheckpoint: () => { throw new Error("unexpected"); },
        loadLearnedCheckpoint: async (rev) => { loadedTarget = rev; },
      });
      assert.equal(rp.checkpoint.source, "latest");
      assert.equal(rp.checkpoint.revision, resumeDashManifest.parent_model_revision);
      assert.equal(rp.checkpoint.revision, loadedTarget.digest);
      assert.equal(rp.checkpoint.bytesVerifiedAvailable, false);
      assert.deepEqual(rp.resolved.architecture, {
        width: resumeDashManifest.width,
        layers: resumeDashManifest.layers,
        heads: resumeDashManifest.heads,
      });
      assert.equal(rp.resolved.optimizerState, "restored");
      assert.equal(rp.seriesId, null);
      assert.equal(rp.modelRevision, null);
      assert.ok(rp.warnings.some((w) => w.code === "CHECKPOINT_BYTES_NOT_VERIFIED"));

      // 4. Separate train-only workload (evalRuns: 0) + large round schedule summarization.
      const largeFile = await writeLaunchJson("large-noeval", {
        launchMode: "fresh",
        initSeed: 9,
        startSeed: 1000,
        rounds: 60,
        runsPerRound: 5,
        evalRuns: 0,
        simulations: 2,
      });
      const largeRes = await runSpire([
        "experiments", "preview", "--config", largeFile, "--schedule-limit", "10", "--state-dir", stateDir, "--json",
      ]);
      assert.equal(largeRes.code, 0, largeRes.stdout);
      assert.ok(largeRes.bytes <= MAX_IPC_RESPONSE_BYTES);
      const lp = largeRes.json.preview;
      assert.deepEqual(lp.workload, {
        trainingRuns: 300,
        heldOutRuns: 0,
        totalRuns: 300,
        simulationsPerDecision: 2,
        rounds: 60,
        runsPerRound: 5,
        evalRunsPerRound: 0,
      });
      assert.equal(lp.schedule.summarized, true);
      assert.equal(lp.schedule.roundsTotal, 60);
      assert.equal(lp.schedule.returned, 10);
      assert.equal(lp.schedule.omittedRounds, 50);
      assert.equal(lp.schedule.heldOutRange, null);
      assert.equal(lp.schedule.heldOutReuse, "disabled");

      // 5. Overlapping seeds (self overlap & ancestor overlap), overflowing seeds, unavailable parent, unknown args.
      const selfOverlapFile = await writeLaunchJson("self-overlap", {
        launchMode: "fresh",
        initSeed: 1,
        startSeed: 100,
        rounds: 2,
        runsPerRound: 10,
        evalRuns: 4,
        evalStartSeed: 115,
      });
      const selfOverlapRes = await runSpire(["experiments", "preview", "--config", selfOverlapFile, "--state-dir", stateDir, "--json"]);
      assert.equal(selfOverlapRes.code, 1);
      assert.equal(selfOverlapRes.json.ok, false);
      assert.match(selfOverlapRes.json.error.message, /outside the training range/);

      const overflowFile = await writeLaunchJson("overflow", {
        launchMode: "fresh",
        initSeed: 1,
        startSeed: Number.MAX_SAFE_INTEGER,
        rounds: 2,
        runsPerRound: 2,
      });
      const overflowRes = await runSpire(["experiments", "preview", "--config", overflowFile, "--state-dir", stateDir, "--json"]);
      assert.equal(overflowRes.code, 1);
      assert.equal(overflowRes.json.ok, false);
      assert.match(overflowRes.json.error.message, /every seed is in range/);

      const missingParentFile = await writeLaunchJson("missing-parent", {
        launchMode: "resume",
        starting: "deadbeef".repeat(8),
        startSeed: 100,
        rounds: 1,
        runsPerRound: 2,
      });
      const missingParentRes = await runSpire(["experiments", "preview", "--config", missingParentFile, "--state-dir", stateDir, "--json"]);
      assert.equal(missingParentRes.code, 1);
      assert.equal(missingParentRes.json.ok, false);
      assert.equal(missingParentRes.json.error.code, "CHECKPOINT_UNAVAILABLE");

      // Ancestor overlap: resuming from latest and picking evalStartSeed inside an ancestor's training range.
      const latestAncestorRange = rp.seedCoverage.ancestorRanges[0];
      assert.ok(latestAncestorRange, "latest checkpoint in fixture should have at least one ancestor training range");
      const ancestorOverlapFile = await writeLaunchJson("ancestor-overlap", {
        launchMode: "resume",
        starting: "latest",
        startSeed: 900,
        rounds: 2,
        runsPerRound: 4,
        evalRuns: 4,
        evalStartSeed: latestAncestorRange.start,
      });
      const ancestorOverlapRes = await runSpire(["experiments", "preview", "--config", ancestorOverlapFile, "--state-dir", stateDir, "--json"]);
      assert.equal(ancestorOverlapRes.code, 1);
      assert.equal(ancestorOverlapRes.json.ok, false);
      assert.match(ancestorOverlapRes.json.error.message, /overlap ancestor training seeds/);

      const unknownFieldFile = await writeLaunchJson("unknown-field", {
        launchMode: "fresh",
        initSeed: 1,
        privateKey: "do-not-accept",
      });
      const unknownFieldRes = await runSpire(["experiments", "preview", "--config", unknownFieldFile, "--state-dir", stateDir, "--json"]);
      assert.equal(unknownFieldRes.code, 1);
      assert.equal(unknownFieldRes.json.ok, false);
      assert.equal(unknownFieldRes.json.error.code, "INVALID_LAUNCH_CONFIG");
      assert.equal(unknownFieldRes.json.error.details.issues[0].field, "privateKey");

      const badArgRes = await runSpire(["experiments", "preview", "--config", freshFile, "--limit", "5", "--state-dir", stateDir, "--json"]);
      assert.equal(badArgRes.code, 1);
      assert.equal(badArgRes.json.error.code, "BAD_ARGS");

      // 6. Verify ZERO side effects: no new manifests, no blob_request sent to publisher, canSign=false, workers=0.
      const statusAfter = (await runSpire(["swarm", "status", "--state-dir", stateDir, "--json"])).json;
      assert.equal(statusAfter.coverage.trackedManifests, initialManifestCount);
      assert.equal(statusAfter.coverage.observedResultChunks, synced.coverage.observedResultChunks);
      assert.equal(statusAfter.browser.canSign, false);
      assert.equal(statusAfter.browser.workers, 0);
      const receivedAfter = await devtools.evaluate(tab.sessionId, "window.__pubReceivedTypes.slice(" + receivedBefore + ")");
      assert.equal(receivedAfter.includes("blob_request"), false, `preview must not fetch blobs: ${JSON.stringify(receivedAfter)}`);
      assert.equal(receivedAfter.includes("manifest"), false);
      assert.equal(receivedAfter.includes("lifecycle"), false);
      assert.equal(receivedAfter.includes("training"), false);

      // 7. Stop daemon + server, restart offline, and verify preview works against cached_offline replica.
      const stopRes = await runSpire(["swarm", "stop", "--state-dir", stateDir, "--json"]);
      assert.equal(stopRes.code, 0, stopRes.stdout);
      await devtools.close(tab).catch(() => {});
      await devtools.call("Target.disposeBrowserContext", { browserContextId }).catch(() => {});
      await stopFixtureServer(service);
      service = null;

      const offlineStart = await runSpire(["swarm", "start", "--config", observerConfigFile, "--state-dir", stateDir, "--json"]);
      assert.equal(offlineStart.code, 0, offlineStart.stdout);
      const offlineStatus = await waitFor(async () => {
        const s = (await runSpire(["swarm", "status", "--state-dir", stateDir, "--json"])).json;
        return s?.ok && s.state === "cached_offline" && s.coverage.trackedManifests === initialManifestCount ? s : null;
      }, "observer restores cached_offline replica for offline preview", 30_000);
      assert.equal(offlineStatus.coverage.state, "cached_offline");

      const offlinePreview = await runSpire(["experiments", "preview", "--config", resumeFile, "--state-dir", stateDir, "--json"]);
      assert.equal(offlinePreview.code, 0, offlinePreview.stdout);
      assert.equal(offlinePreview.json.state, "cached_offline");
      assert.equal(offlinePreview.json.coverage.state, "cached_offline");
      assert.equal(offlinePreview.json.preview.checkpoint.revision, rp.checkpoint.revision);
      assert.ok(offlinePreview.json.preview.warnings.some((w) => w.code === "OFFLINE_CACHED_OBSERVATION"));

      const finalStop = await runSpire(["swarm", "stop", "--state-dir", stateDir, "--json"]);
      assert.equal(finalStop.code, 0, finalStop.stdout);
    } finally {
      await runSpire(["swarm", "stop", "--state-dir", stateDir, "--json"]).catch(() => {});
    }
  });
} finally {
  if (service) await stopFixtureServer(service);
  await rm(workDir, { recursive: true, force: true });
}

console.log(JSON.stringify({ ok: true, suite: "preview_cli_test", port: fixedPort }));
