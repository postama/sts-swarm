import assert from "node:assert/strict";
import test from "node:test";
import { exportBackup, keyStorage, strictRoomCredentials } from "./authority.js";
import {
  createControllerAdapter,
} from "./controller.js";

const PUB_A = "a".repeat(64);
const ENG_A = "b".repeat(64);

function withMockBrowserGlobals(fn) {
  const storage = new Map();
  const prev = {
    location: globalThis.location,
    localStorage: globalThis.localStorage,
    navigator: globalThis.navigator,
    addEventListener: globalThis.addEventListener,
    fetch: globalThis.fetch,
  };
  globalThis.location = new URL("http://127.0.0.1:8787/controller.html");
  globalThis.localStorage = {
    getItem: (k) => (storage.has(k) ? storage.get(k) : null),
    setItem: (k, v) => { storage.set(k, String(v)); },
    removeItem: (k) => { storage.delete(k); },
    clear: () => { storage.clear(); },
    get length() { return storage.size; },
  };
  Object.defineProperty(globalThis, "navigator", {
    value: { hardwareConcurrency: 4 },
    configurable: true,
    writable: true,
  });
  globalThis.addEventListener = () => {};
  globalThis.fetch = async () => ({
    ok: true,
    json: async () => ({ engine_version: ENG_A }),
  });
  return Promise.resolve()
    .then(() => fn({ storage }))
    .finally(() => {
      globalThis.location = prev.location;
      globalThis.localStorage = prev.localStorage;
      Object.defineProperty(globalThis, "navigator", {
        value: prev.navigator,
        configurable: true,
        writable: true,
      });
      globalThis.addEventListener = prev.addEventListener;
      globalThis.fetch = prev.fetch;
    });
}

test("controller adapter exposes only the frozen bounded allowlist", () => {
  const adapter = createControllerAdapter({ createSession: () => { throw new Error("unused"); } });
  assert.equal(Object.isFrozen(adapter), true);
  assert.deepEqual(Object.keys(adapter), ["init", "status", "replica", "queryExperimentsList", "queryExperimentShow", "queryExperimentBehavior", "queryRoundsCompare", "queryRoundsCompareInputs", "queryRoundProgress", "startRoundWatch", "cancelRoundWatch", "queryRoundReplay", "queryRoundsAnalyze", "queryExperimentPreview", "validateLaunchConfig", "formatManifestId", "loadAnalytics", "setAuthorizedSeries", "setPausedSeries", "enableProgression", "launchExperiment", "extendExperiment", "applyLifecycleRevisions", "reconcileLifecycleRevisions", "reconcileLaunch", "recoverOutbox", "close"]);
  for (const forbidden of [
    "invite", "importKey", "backup", "clearLocalCache",
    "reserveFinalPanel", "startFinalComparison", "lifecycle", "start", "stop",
  ]) {
    assert.equal(Object.hasOwn(adapter, forbidden), false, `forbidden method ${forbidden} must not exist`);
  }
});

test("controller pushes enriched OTP watch events only while initialized and open", async () => {
  await withMockBrowserGlobals(async () => {
    const previous = globalThis.__spireWatchEvent;
    const pushed = [];
    globalThis.__spireWatchEvent = (value) => pushed.push(JSON.parse(value));
    let onWatchEvent;
    const session = { connect: async () => {}, snapshot: () => ({ engineVersion: ENG_A }), close() {} };
    const adapter = createControllerAdapter({ createSession: (_change, options) => {
      onWatchEvent = options.onWatchEvent;
      return session;
    } });
    try {
      await adapter.init({ room: "main", admin: PUB_A, engineVersion: ENG_A });
      onWatchEvent({ event: "round_watch_event", watch: { id: "w" } });
      assert.equal(pushed.length, 1);
      assert.equal(pushed[0].event, "round_watch_event");
      assert.equal(pushed[0].status.mode, "controller");
      adapter.close();
      onWatchEvent({ event: "round_watch_event", watch: { id: "w" } });
      assert.equal(pushed.length, 1);
    } finally {
      if (previous === undefined) delete globalThis.__spireWatchEvent;
      else globalThis.__spireWatchEvent = previous;
    }
  });
});

test("controller status exposes the verified update and paused progression", async () => {
  const targetVersion = "c".repeat(64);
  const adapter = createControllerAdapter({ createSession: () => ({
    connect: async () => {},
    snapshot: () => ({
      engineVersion: ENG_A, canSign: true, progressionEnabled: false,
      engineUpdate: { status: "update_available", targetVersion },
      updatingPeers: { worker: targetVersion },
    }),
  }) });
  await adapter.init({ room: "main", admin: PUB_A, engineVersion: ENG_A });
  const status = adapter.status();
  assert.deepEqual(status.engineUpdate, { status: "update_available", targetVersion });
  assert.deepEqual(status.updatingPeers, { worker: targetVersion });
  assert.equal(status.progressionEnabled, false);
  assert.equal(status.canSign, true);
  assert.equal(status.workers, 0);
});

test("controller adapter init enforces pins and rejects unknown keys", async () => {
  let connected;
  const adapter = createControllerAdapter({ createSession: () => ({ connect: async (config) => { connected = config; }, snapshot: () => ({ engineVersion: ENG_A, canSign: true, progressionEnabled: false, workers: 0 }), close() {} }) });
  await assert.rejects(() => adapter.init({ room: "main", admin: PUB_A, engineVersion: ENG_A, invite: "secret" }),
    /Unexpected controller configuration keys: invite/);
  await assert.rejects(() => adapter.init({ room: "main", admin: "bad", engineVersion: ENG_A }), /Ed25519 public key/);
  await adapter.init({ room: "main", admin: PUB_A, engineVersion: ENG_A, authorizedSeries: ["s2", "s1", "s2"] });
  assert.deepEqual(connected.authorizedSeries, ["s1", "s2"]);
});

test("controller shared reads guard lifecycle and preserve preview field issue shape", async () => {
  let snap = {
    room: "main",
    experiments: [{
      manifest: { id: "series:1", series_id: "series", round: 1, rounds: 1, phase: "train", created_at: 10 },
      lifecycle: { status: "active", revision: 0 }, results: [], training: null,
    }],
    learnedModels: [], finalPanels: {}, finalConflicts: {},
  };
  const session = {
    connect: async () => {},
    snapshot: () => snap,
    close() {},
    loadAnalytics: async () => { throw new Error("failed ?invite=controller-secret"); },
    previewLaunch: async () => {
      const error = new Error("bad ?invite=controller-secret");
      error.field = "config.rounds";
      throw error;
    },
    replayAvailability: () => null,
    inspect: async () => null,
    roundProgress: async (seriesId, round) => ({ ok: true, progress: { seriesId, round } }),
    startRoundWatch: async (options) => ({ ok: true, watch: options }),
    cancelRoundWatch: async () => ({ ok: true }),
  };
  const adapter = createControllerAdapter({ createSession: () => session });
  const reads = ["replica", "queryExperimentsList", "queryExperimentShow", "queryExperimentBehavior", "queryRoundsCompare", "queryRoundsCompareInputs", "queryRoundProgress", "startRoundWatch", "cancelRoundWatch", "queryRoundReplay", "queryRoundsAnalyze", "queryExperimentPreview", "loadAnalytics"];
  for (const method of reads) await assert.rejects(async () => adapter[method](...(method === "loadAnalytics" ? ["c".repeat(64)] : [])), /not initialized/);
  await adapter.init({ room: "main", admin: PUB_A, engineVersion: ENG_A });
  assert.equal(adapter.replica().experiments[0].manifest.id, "series:1");
  const list = adapter.queryExperimentsList();
  assert.equal(list.status.mode, "controller");
  assert.equal(list.ok, true);
  const show = adapter.queryExperimentShow({ seriesId: "series" });
  assert.equal(show.status.mode, "controller");
  assert.equal(show.ok, true);
  assert.equal((await adapter.queryExperimentBehavior()).status.mode, "controller");
  assert.deepEqual((await adapter.queryRoundProgress({ seriesId: "series", round: 3 })).report.progress,
    { seriesId: "series", round: 3 });
  assert.deepEqual((await adapter.startRoundWatch({ id: "w" })).watch, { id: "w" });
  assert.deepEqual((await adapter.cancelRoundWatch({ id: "w", reason: "done" })).status.mode, "controller");
  for (const method of ["queryRoundsCompare", "queryRoundsCompareInputs", "queryRoundProgress"]) {
    const result = await adapter[method](null);
    assert.equal(result.status.mode, "controller");
    assert.equal(result.ok, false);
  }
  await assert.rejects(() => adapter.loadAnalytics("c".repeat(64)), /\?invite=\[redacted\]/);
  const preview = await adapter.queryExperimentPreview();
  assert.equal(preview.error.field, "config.rounds");
  assert.equal(preview.error.code, "INVALID_LAUNCH_PROPOSAL");
  assert.equal(preview.error.message, "bad ?invite=[redacted]");
  assert.equal(preview.error.details, undefined);
  adapter.close();
  for (const method of reads) await assert.rejects(async () => adapter[method](...(method === "loadAnalytics" ? ["c".repeat(64)] : [])), /closed/);
});

test("strictRoomCredentials fails on missing or mismatched key without generating any identity", async () => {
  await withMockBrowserGlobals(async ({ storage }) => {
    const origin = "ws://127.0.0.1:8787";
    await assert.rejects(
      () => strictRoomCredentials(origin, "main", PUB_A),
      (err) => err.code === "KEY_MISSING",
    );
    assert.equal(storage.size, 0, "must not generate or write any key on KEY_MISSING");

    // Generate a real keypair for a different room/public key and verify mismatch rejection.
    const pair = await crypto.subtle.generateKey("Ed25519", true, ["sign", "verify"]);
    const pubBytes = new Uint8Array(await crypto.subtle.exportKey("raw", pair.publicKey));
    const pubHex = Array.from(pubBytes, (b) => b.toString(16).padStart(2, "0")).join("");
    const backup = await exportBackup({ pin: { room: "main", publicHex: pubHex }, privateKey: pair.privateKey });

    // Mismatched public key -> KEY_MISMATCH
    storage.set(keyStorage(origin, "main"), JSON.stringify(backup));
    await assert.rejects(
      () => strictRoomCredentials(origin, "main", PUB_A),
      (err) => err.code === "KEY_MISMATCH",
    );

    // Matching room + public key succeeds
    const loaded = await strictRoomCredentials(origin, "main", pubHex);
    assert.equal(loaded.pin.publicHex, pubHex);
    assert.equal(loaded.pin.room, "main");
    assert.ok(loaded.privateKey);
  });
});

test("createSession in controller mode blocks compute workers, final panels, invites, key export/import, and cache clear", async () => {
  await withMockBrowserGlobals(async () => {
    const { createSession } = await import("./session.js");
    const session = createSession(() => {}, { mode: "controller" });
    try {
      await assert.rejects(() => session.start(1), /Controller mode cannot start compute workers/);
      await assert.rejects(() => session.clearLocalCache(), /Controller mode cannot clear the local cache/);
      await assert.rejects(() => session.reserveFinalPanel("s1", {}), /Controller mode cannot reserve a final panel/);
      await assert.rejects(() => session.startFinalComparison("s1", {}), /Controller mode cannot start a final comparison/);
      await assert.rejects(() => session.invite(), /Controller mode cannot sign invites/);
      await assert.rejects(() => session.importKey(null), /Controller mode cannot import an admin key/);
      assert.throws(() => session.backup(), /Controller mode has no admin key backup export/);
      assert.equal(session.replayWorkerStarted(), false);
      await assert.rejects(() => session.inspect("m1", 0, 1, { mode: "verify" }), /Controller mode only supports recorded-action playback/);
      await assert.rejects(() => session.inspect("m1", 0, 1, { mode: "playback" }), /The swarm is unavailable/);
      assert.equal(session.replayWorkerStarted(), false);
    } finally {
      session.close();
    }
  });
});

test("controller paired analysis captures status and cancels playback on close", async () => {
  const experiments = [1, 2].map((round) => ({
    manifest: {
      id: `s1:${round}:eval`,
      series_id: "s1",
      round,
      rounds: 2,
      phase: "eval",
      eval_panel: "development",
      workload: "campaign_self_play",
      ascension: 0,
      character: "all",
      simulations: 4,
      start_seed: 100,
      eval_start_seed: 100,
      eval_runs: 1,
      chunk_size: 1,
      chunk_count: 1,
      model_revision: String(round).repeat(64),
      engine_version: ENG_A,
    },
    lifecycle: { status: "active", revision: 0 },
    results: [{
      chunk_index: 0,
      digest: String(round + 2).repeat(64),
      summary: { count: 1, wins: 0, losses: 1, total_floors: round },
    }],
  }));
  let connected = 1;
  const playbackCalls = [];
  const session = {
    connect: async () => {},
    snapshot: () => ({ engineVersion: ENG_A, connected, experiments }),
    replayAvailability: () => true,
    inspect: async (manifestId, chunkIndex, seed, { mode }) => {
      playbackCalls.push({ manifestId, chunkIndex, seed, mode });
      connected = 0;
      return { floors: [{
        act: 1, floor: 1, room: "r1", kind: "combat", decisions: [{ kind: "enter_room" }],
      }] };
    },
  };
  const adapter = createControllerAdapter({ createSession: () => session });
  await adapter.init({ room: "main", admin: PUB_A, engineVersion: ENG_A });

  const options = { seriesId: "s1", baselineRound: 1, comparisonRound: 2, timeoutMs: 5000 };
  const result = await adapter.queryRoundsAnalyze(options);
  assert.equal(result.ok, true, result.error?.message);
  assert.equal(result.status.mode, "controller");
  assert.equal(result.status.connection.readyPeerCount, 1);
  assert.equal(result.report.replayCoverage.analyzedPairs, 1);
  assert.deepEqual(playbackCalls, experiments.map(({ manifest }) => ({
    manifestId: manifest.id, chunkIndex: 0, seed: 100, mode: "playback",
  })));

  const playbackStarted = Promise.withResolvers();
  session.inspect = (_manifestId, _chunkIndex, _seed, { signal }) => new Promise((_resolve, reject) => {
    signal.addEventListener("abort", () => reject(signal.reason), { once: true });
    playbackStarted.resolve(signal);
  });

  const pending = adapter.queryRoundsAnalyze(options);
  const playbackSignal = await playbackStarted.promise;
  adapter.close();
  await assert.rejects(pending, /Session closed/);
  assert.equal(playbackSignal.aborted, true);
});
