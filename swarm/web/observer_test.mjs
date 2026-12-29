import assert from "node:assert/strict";
import { readFile } from "node:fs/promises";
import { parseArgs } from "node:util";
import { attachRelay } from "../signaling/local.mjs";
import { inviteLifetimeMs, roomAdmission, signInvite } from "../signaling/invite.mjs";
import { roomName } from "../signaling/room.mjs";
import { waitFor, withChrome } from "./chrome.mjs";
import { loadSwarmAssets, serve } from "./hosting.mjs";
import { buildSignedFixture } from "./signed_fixture.mjs";

const { values: options } = parseArgs({
  options: {
    headless: { type: "boolean" },
    "skip-build": { type: "boolean" },
    chrome: { type: "string" },
  },
});
if (!options.headless) throw new Error("Run with --headless");

function instrumentObserverPage() {
  window.observerWorkers = [];
  window.observerSentMessages = [];
  const RealWorker = window.Worker;
  window.Worker = class extends RealWorker {
    constructor(url, opts) {
      window.observerWorkers.push(new URL(String(url), location.href).pathname);
      super(url, opts);
    }
  };
  const send = RTCDataChannel.prototype.send;
  RTCDataChannel.prototype.send = function (payload) {
    if (typeof payload === "string") {
      try {
        window.observerSentMessages.push(JSON.parse(payload));
      } catch {
        // Ignore non-JSON frames.
      }
    }
    return send.call(this, payload);
  };
}

async function openObserverTab(devtools, origin, { browserContextId, beforeNav } = {}) {
  const { targetId } = await devtools.call("Target.createTarget", { url: "about:blank", browserContextId });
  const { sessionId } = await devtools.call("Target.attachToTarget", { targetId, flatten: true });
  await devtools.call("Page.enable", {}, sessionId);
  await devtools.call("Page.addScriptToEvaluateOnNewDocument", {
    source: `(${instrumentObserverPage.toString()})()`,
  }, sessionId);
  if (beforeNav) {
    await devtools.call("Page.navigate", { url: `${origin}/observer.html` }, sessionId);
    await waitFor(() => devtools.evaluate(sessionId, "Boolean(window.spireObserver)"), "observer page (pre-seed)");
    await devtools.evaluate(sessionId, beforeNav);
    await devtools.call("Page.reload", {}, sessionId);
  } else {
    await devtools.call("Page.navigate", { url: `${origin}/observer.html` }, sessionId);
  }
  await waitFor(() => devtools.evaluate(sessionId, "Boolean(window.spireObserver)"), "observer adapter");
  return { sessionId, targetId };
}

async function verify(devtools, origin, engineVersion, fixture) {
  const wsOrigin = origin.replace(/^http/, "ws");
  const room = fixture.backup.room;
  const validInvite = await signInvite({ room, exp: Date.now() + inviteLifetimeMs }, fixture.keys.privateKey);
  const expiredInvite = await signInvite({ room, exp: Date.now() - 10_000 }, fixture.keys.privateKey);
  const wrongEngine = engineVersion.startsWith("0") ? `1${engineVersion.slice(1)}` : `0${engineVersion.slice(1)}`;
  const supersededEngine = engineVersion.startsWith("f") ? `e${engineVersion.slice(1)}` : `f${engineVersion.slice(1)}`;

  const { browserContextId: publisherContext } = await devtools.call("Target.createBrowserContext");
  let publisher;
  try {
    // Seed ONLY the fixture publisher (as a non-signing control peer so it never auto-advances train5).
    const pubUrl = new URL("/control.html", origin);
    pubUrl.searchParams.set("room", room);
    pubUrl.searchParams.set("admin", fixture.pin);
    pubUrl.searchParams.set("invite", validInvite);
    publisher = await devtools.open(pubUrl.href, `(async () => {
      const { LocalStore } = await import("/test-local-store.mjs");
      const store = new LocalStore(${JSON.stringify({ room, publicHex: fixture.pin, engineVersion })});
      await store.persist(${JSON.stringify(fixture.messages)});
    })()`, { browserContextId: publisherContext });

    await waitFor(
      () => devtools.evaluate(publisher.sessionId, "swarmStatus().joined && swarmStatus().experiments.length === 3"),
      "fixture publisher restores seeded records and joins private relay",
    );

    // --- Case 1: Empty isolated observer joins private relay with valid invite and syncs over mesh ---
    const { browserContextId: obsContext1 } = await devtools.call("Target.createBrowserContext");
    try {
      const obs = await openObserverTab(devtools, origin, { browserContextId: obsContext1 });
      const evalObs = (expr) => devtools.evaluate(obs.sessionId, expr);

      // Verify narrow frozen allowlist on window.spireObserver.
      const adapterMeta = await evalObs(`({
        keys: Object.keys(window.spireObserver),
        frozen: Object.isFrozen(window.spireObserver),
        descriptor: Object.getOwnPropertyDescriptor(window, "spireObserver"),
      })`);
      assert.deepEqual(adapterMeta.keys, [
        "init", "status", "replica", "queryExperimentsList", "queryExperimentShow",
        "queryExperimentBehavior", "queryRoundsCompare", "queryRoundsCompareInputs",
        "queryRoundProgress", "startRoundWatch", "cancelRoundWatch", "queryRoundReplay", "queryRoundsAnalyze",
        "queryExperimentPreview", "loadAnalytics", "close",
      ]);
      assert.equal(adapterMeta.frozen, true);
      assert.equal(adapterMeta.descriptor.writable, false);
      assert.equal(adapterMeta.descriptor.configurable, false);

      // Initialize observer with invite passed through adapter (NOT in URL).
      const initStatus = await evalObs(`window.spireObserver.init(${JSON.stringify({
        room,
        admin: fixture.pin,
        engineVersion,
        signaling: wsOrigin,
        invite: validInvite,
      })})`);
      assert.equal(initStatus.initialized, true);
      assert.equal(initStatus.room, room);
      assert.equal(initStatus.publicKey, fixture.pin);
      assert.equal(initStatus.engineVersion, engineVersion);
      assert.equal(initStatus.canSign, false);
      assert.equal(initStatus.hasBackup, false);
      assert.equal(initStatus.workers, 0);
      assert.equal(await evalObs("location.search"), "");

      // Wait for explicit readiness: OTP ready, relay admitted, peer link ready, sync batch completed.
      const syncedStatus = await waitFor(async () => {
        const s = await evalObs("window.spireObserver.status()");
        if (s.controlFailed) throw new Error(`Observer control VM failed: ${s.error}`);
        return s.otpReady && s.connection.relayAdmitted && s.connection.readyPeerCount === 1 &&
          s.connection.receivedSyncBatches >= 1 && !s.connection.applyingSync &&
          s.replica.experimentCount === 3 ? s : null;
      }, "observer syncs fixture replica over WebRTC mesh", 45_000);

      assert.equal(syncedStatus.room, room);
      assert.equal(syncedStatus.publicKey, fixture.pin);
      assert.equal(syncedStatus.engineVersion, engineVersion);
      assert.equal(syncedStatus.expectedEngineVersion, engineVersion);
      assert.equal(syncedStatus.connection.state, "synced");
      assert.equal(syncedStatus.connection.admissionRejected, false);
      assert.equal(syncedStatus.replica.state, "synced");
      assert.equal(syncedStatus.replica.trackedManifests, 3);
      assert.equal(syncedStatus.replica.expectedResultChunks, 16);
      assert.equal(syncedStatus.replica.observedResultChunks, 16);
      assert.equal(syncedStatus.replica.completedManifests, 3);
      assert.ok(syncedStatus.connection.lastSyncBatchAt > 0);
      assert.equal(JSON.stringify(syncedStatus).includes(validInvite), false);

      const rep = await evalObs("window.spireObserver.replica()");
      assert.equal(JSON.stringify(rep).includes(validInvite), false);
      assert.equal(rep.room, room);
      assert.equal(rep.publicKey, fixture.pin);
      assert.equal(rep.engineVersion, engineVersion);
      assert.equal(rep.experiments.length, 3);

      const byId = new Map(rep.experiments.map((entry) => [entry.manifest.id, entry]));
      const sortResults = (list) => list.toSorted((a, b) => a.chunk_index - b.chunk_index);
      assert.deepEqual(byId.get(fixture.eval1.manifest.id).manifest, fixture.eval1.manifest);
      assert.deepEqual(sortResults(byId.get(fixture.eval1.manifest.id).results), sortResults(fixture.eval1.results));
      assert.deepEqual(byId.get(fixture.eval2.manifest.id).manifest, fixture.eval2.manifest);
      assert.deepEqual(sortResults(byId.get(fixture.eval2.manifest.id).results), sortResults(fixture.eval2.results));
      assert.deepEqual(byId.get(fixture.train5.id).manifest, fixture.train5);
      assert.deepEqual(sortResults(byId.get(fixture.train5.id).results), sortResults(fixture.train5Results));
      assert.deepEqual(byId.get(fixture.train5.id).training, fixture.training5);

      // Wait for an observed OTP scheduler evaluation with auto-advanceable train5 state present.
      const beforeTicks = syncedStatus.schedulerTicks;
      const afterTickStatus = await waitFor(async () => {
        const s = await evalObs("window.spireObserver.status()");
        return s.schedulerTicks > beforeTicks ? s : null;
      }, "observed OTP scheduler evaluation after sync", 15_000);
      assert.equal(afterTickStatus.replica.experimentCount, 3, "observer must not publish eval5");
      assert.equal(afterTickStatus.workers, 0);
      assert.equal(afterTickStatus.canSign, false);

      // Check workers started (only the pinned Popcorn control worker), zero WASM simulator, zero signed messages.
      const workers = await evalObs("window.observerWorkers");
      assert.ok(workers.length >= 1 && workers.every((path) => path === `/engine/${engineVersion}/out/worker.mjs`),
        `Unexpected worker boots: ${JSON.stringify(workers)}`);
      assert.equal(await evalObs('performance.getEntriesByType("resource").some(({ name }) => new URL(name).pathname.includes("/rust_wasm/"))'), false);

      const sent = await evalObs("window.observerSentMessages");
      const hello = sent.find((m) => m.type === "hello");
      assert.ok(hello, "observer sent hello handshake");
      assert.equal(hello.workers, 0);
      assert.equal(hello.runtime, "control_plane");
      assert.deepEqual(sent.filter((m) => m.signature), [], "observer emitted no signed records");
      assert.deepEqual(
        sent.filter((m) => ["manifest", "lifecycle", "training", "claim"].includes(m.type)),
        [],
        "observer emitted no authoritative or claim messages",
      );

      // No admin key or invite saved to localStorage.
      const storageKeys = await evalObs("Object.keys(localStorage)");
      assert.equal(storageKeys.some((k) => k.startsWith("spire-admin:") || k.startsWith("spire-worker-invite:")), false);

      await evalObs("window.spireObserver.close()");
    } finally {
      await devtools.call("Target.disposeBrowserContext", { browserContextId: obsContext1 });
    }

    // --- Case 2A: Missing required pins create no admin key ---
    const { browserContextId: obsContextMissing } = await devtools.call("Target.createBrowserContext");
    try {
      const obs = await openObserverTab(devtools, origin, { browserContextId: obsContextMissing });
      const evalObs = (expr) => devtools.evaluate(obs.sessionId, expr);
      for (const badConfig of [
        { admin: fixture.pin, engineVersion, signaling: wsOrigin },
        { room, engineVersion, signaling: wsOrigin },
        { room, admin: fixture.pin, signaling: wsOrigin },
      ]) {
        await assert.rejects(() => evalObs(`window.spireObserver.init(${JSON.stringify(badConfig)})`));
      }
      assert.deepEqual(await evalObs("Object.keys(localStorage)"), []);
      assert.equal(await evalObs("window.observerWorkers.length"), 0);
    } finally {
      await devtools.call("Target.disposeBrowserContext", { browserContextId: obsContextMissing });
    }

    // --- Case 2B: Wrong engine pin fails BEFORE IndexedDB pruning/restore and BEFORE mesh connect ---
    const { browserContextId: obsContextEngine } = await devtools.call("Target.createBrowserContext");
    try {
      const sentinelSeed = `(async () => {
        const { LocalStore } = await import("/test-local-store.mjs");
        const oldStore = new LocalStore(${JSON.stringify({ room, publicHex: fixture.pin, engineVersion: supersededEngine })});
        await oldStore.persist([${JSON.stringify(fixture.eval1.manifest)}]);
      })()`;
      const obs = await openObserverTab(devtools, origin, {
        browserContextId: obsContextEngine,
        beforeNav: sentinelSeed,
      });
      const evalObs = (expr) => devtools.evaluate(obs.sessionId, expr);
      await assert.rejects(
        () => evalObs(`window.spireObserver.init(${JSON.stringify({
          room, admin: fixture.pin, engineVersion: wrongEngine, signaling: wsOrigin, invite: validInvite,
        })})`),
        /Engine version mismatch/,
      );
      const st = await evalObs("window.spireObserver.status()");
      assert.equal(st.initialized, false);
      assert.equal(st.connection.relayAdmitted, false);
      assert.equal(JSON.stringify(st).includes(validInvite), false);
      assert.equal(await evalObs('Object.keys(localStorage).some((k) => k.startsWith("spire-admin:"))'), false);
      assert.equal(await evalObs("window.observerWorkers.length"), 0);
      // Confirm superseded IndexedDB record was NOT pruned.
      const remaining = await evalObs(`(async () => {
        const { LocalStore } = await import("/test-local-store.mjs");
        const oldStore = new LocalStore(${JSON.stringify({ room, publicHex: fixture.pin, engineVersion: supersededEngine })});
        return (await oldStore.load()).length;
      })()`);
      assert.equal(remaining, 1, "engine mismatch must reject before IndexedDB pruning");
    } finally {
      await devtools.call("Target.disposeBrowserContext", { browserContextId: obsContextEngine });
    }

    // --- Case 2C: Expired invite rejected by private relay, creates no admin key, scrubs invite ---
    const { browserContextId: obsContextExpired } = await devtools.call("Target.createBrowserContext");
    try {
      const obs = await openObserverTab(devtools, origin, { browserContextId: obsContextExpired });
      const evalObs = (expr) => devtools.evaluate(obs.sessionId, expr);
      await evalObs(`window.spireObserver.init(${JSON.stringify({
        room, admin: fixture.pin, engineVersion, signaling: wsOrigin, invite: expiredInvite,
      })})`);
      const rejected = await waitFor(async () => {
        const s = await evalObs("window.spireObserver.status()");
        return s.connection.admissionRejected ? s : null;
      }, "private relay rejects expired observer invite", 20_000);
      assert.equal(rejected.connection.relayAdmitted, false);
      assert.equal(rejected.connection.readyPeerCount, 0);
      assert.match(rejected.error, /admission was rejected/i);
      assert.equal(JSON.stringify(rejected).includes(expiredInvite), false);
      assert.equal(await evalObs('Object.keys(localStorage).some((k) => k.startsWith("spire-admin:"))'), false);
      await evalObs("window.spireObserver.close()");
    } finally {
      await devtools.call("Target.disposeBrowserContext", { browserContextId: obsContextExpired });
    }

    // --- Case 3: Matching saved admin backup in observer storage grants NO signing or compute authority ---
    const { browserContextId: obsContextBackup } = await devtools.call("Target.createBrowserContext");
    try {
      const backupKey = `spire-admin:${wsOrigin}/${room}`;
      const obs = await openObserverTab(devtools, origin, {
        browserContextId: obsContextBackup,
        beforeNav: `localStorage.setItem(${JSON.stringify(backupKey)}, ${JSON.stringify(JSON.stringify(fixture.backup))})`,
      });
      const evalObs = (expr) => devtools.evaluate(obs.sessionId, expr);
      assert.ok(await evalObs(`localStorage.getItem(${JSON.stringify(backupKey)})`), "matching admin backup seeded");

      await evalObs(`window.spireObserver.init(${JSON.stringify({
        room, admin: fixture.pin, engineVersion, signaling: wsOrigin, invite: validInvite,
      })})`);
      const synced = await waitFor(async () => {
        const s = await evalObs("window.spireObserver.status()");
        return s.otpReady && s.connection.relayAdmitted && s.connection.readyPeerCount === 1 &&
          s.connection.receivedSyncBatches >= 1 && !s.connection.applyingSync &&
          s.replica.experimentCount === 3 ? s : null;
      }, "observer with seeded backup syncs without signing authority", 45_000);

      assert.equal(synced.canSign, false);
      assert.equal(synced.hasBackup, false);
      assert.equal(synced.workers, 0);
      assert.equal(synced.runtime, "control_plane");

      const beforeBackupTicks = synced.schedulerTicks;
      const afterTick = await waitFor(async () => {
        const s = await evalObs("window.spireObserver.status()");
        return s.schedulerTicks > beforeBackupTicks ? s : null;
      }, "observed OTP scheduler evaluation with seeded backup", 15_000);
      assert.equal(afterTick.canSign, false);
      assert.equal(afterTick.replica.experimentCount, 3);

      const workers = await evalObs("window.observerWorkers");
      assert.ok(workers.length >= 1 && workers.every((path) => path === `/engine/${engineVersion}/out/worker.mjs`));
      const sent = await evalObs("window.observerSentMessages");
      assert.deepEqual(sent.filter((m) => m.signature), [], "seeded backup must never cause signed emissions");
      await evalObs("window.spireObserver.close()");
    } finally {
      await devtools.call("Target.disposeBrowserContext", { browserContextId: obsContextBackup });
    }

    return {
      verified: true,
      room,
      engineVersion,
      cases: [
        "private-room-sync",
        "missing-pins",
        "wrong-engine-pre-prune",
        "expired-invite-rejected",
        "seeded-backup-no-signing",
      ],
    };
  } finally {
    if (publisher) await devtools.close(publisher).catch(() => {});
    await devtools.call("Target.disposeBrowserContext", { browserContextId: publisherContext });
  }
}

const assets = await loadSwarmAssets(options["skip-build"]);
assets.set("/test-local-store.mjs", {
  raw: await readFile(new URL("./local_store.mjs", import.meta.url)),
  type: "text/javascript",
});
const { engine_version: engineVersion } = JSON.parse(assets.get("/engine-version.json").raw.toString("utf8"));
const fixtureRoom = "observer-m1-verify";
const fixture = await buildSignedFixture(fixtureRoom, engineVersion, { includeTrainResults: true });
const service = await serve(assets, {
  attach: (server) => attachRelay(server, { adminKey: fixture.pin }),
  handleRequest: async (request, response) => {
    const url = new URL(request.url, "http://127.0.0.1");
    const room = roomName(url.pathname);
    if (!room) return false;
    const denied = await roomAdmission(url, room, fixture.pin, request.headers.upgrade);
    if (!denied) return false;
    response.writeHead(denied.status, Object.fromEntries(denied.headers.entries()));
    response.end(await denied.text());
    return true;
  },
});
try {
  const result = await withChrome(options.chrome, (devtools) => verify(devtools, service.origin, engineVersion, fixture));
  console.log(JSON.stringify(result, null, 2));
} finally {
  for (const socket of service.relay.clients) socket.terminate();
  service.relay.close();
  service.server.closeAllConnections();
  service.server.close();
}
