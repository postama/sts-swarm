import assert from "node:assert/strict";
import { test } from "node:test";
import {
  createObserverAdapter,
  deriveObserverConnectionState,
  deriveObserverCoverage,
  deriveObserverReplicaState,
  sanitizeObserverMessage,
} from "./observer.js";

const validPin = "a".repeat(64);
const validEngine = "b".repeat(64);
const validInvite = "eyJyb29tIjoibWFpbiIsImV4cCI6OTk5OTk5OTk5OTk5OX0." + "A".repeat(86);

function makeFakeSession(overrides = {}) {
  let state = {
    peerId: "peer-1",
    room: "main",
    publicKey: undefined,
    joined: false,
    connecting: false,
    locked: false,
    connected: 0,
    readyPeers: [],
    applyingSync: false,
    runtime: "control_plane",
    workers: 0,
    canSign: false,
    hasBackup: false,
    otpReady: false,
    controlFailed: false,
    error: "",
    engineVersion: validEngine,
    expectedEngineVersion: undefined,
    engineMismatch: false,
    source: "stale/store-only",
    sync: undefined,
    experiments: [],
    learnedModels: [],
    finalPanels: {},
    finalConflicts: {},
    localStorageStatus: "Connect to use the browser cache.",
    ...overrides.initialState,
  };
  const calls = [];
  return {
    calls,
    setState(patch) {
      state = { ...state, ...patch };
    },
    session: {
      snapshot: () => state,
      connect: async (input) => {
        calls.push(["connect", input]);
        if (overrides.connect) return overrides.connect(input, (patch) => { state = { ...state, ...patch }; });
        state = {
          ...state,
          room: input.room,
          publicKey: input.admin,
          expectedEngineVersion: input.engineVersion,
          otpReady: true,
          joined: true,
          sync: { requests: 1, sentManifests: 0, sentResults: 0, receivedBatches: 0, lastBatchAt: null },
        };
      },
      loadAnalytics: async (digest, opts) => {
        calls.push(["loadAnalytics", digest, opts]);
        if (overrides.loadAnalytics) return overrides.loadAnalytics(digest, opts);
        return { digest, rounds: 1 };
      },
      roundProgress: async (seriesId, round) => { calls.push(["roundProgress", seriesId, round]); return { ok: true, progress: { seriesId, round } }; },
      startRoundWatch: async (options) => { calls.push(["startRoundWatch", options]); return { ok: true, watch: options }; },
      cancelRoundWatch: async (id, reason) => { calls.push(["cancelRoundWatch", id, reason]); return { ok: true }; },
      close: () => {
        calls.push(["close"]);
      },
      // Non-allowlisted methods that must never leak through the observer adapter.
      start: () => { throw new Error("must not be exposed"); },
      publish: () => { throw new Error("must not be exposed"); },
      backup: () => { throw new Error("must not be exposed"); },
      importKey: () => { throw new Error("must not be exposed"); },
    },
  };
}

test("observer adapter exposes only the frozen read-only allowlist", () => {
  const fake = makeFakeSession();
  const adapter = createObserverAdapter({
    createSession: (_onChange, opts) => {
      assert.equal(opts.mode, "observer");
      assert.equal(typeof opts.onWatchEvent, "function");
      return fake.session;
    },
  });
  assert.equal(Object.isFrozen(adapter), true);
  assert.deepEqual(Object.keys(adapter), ["init", "status", "replica", "queryExperimentsList", "queryExperimentShow", "queryExperimentBehavior", "queryRoundsCompare", "queryRoundsCompareInputs", "queryRoundProgress", "startRoundWatch", "cancelRoundWatch", "queryRoundReplay", "queryRoundsAnalyze", "queryExperimentPreview", "loadAnalytics", "close"]);
  for (const forbidden of ["session", "start", "stop", "publish", "launch", "lifecycle", "invite", "importKey", "backup", "clearLocalCache", "inspect", "eval"]) {
    assert.equal(Object.hasOwn(adapter, forbidden), false);
    assert.equal(adapter[forbidden], undefined);
  }
});

test("observer pushes enriched OTP watch events only while initialized and open", async () => {
  const previous = globalThis.__spireWatchEvent;
  const pushed = [];
  globalThis.__spireWatchEvent = (value) => pushed.push(JSON.parse(value));
  const fake = makeFakeSession();
  let onWatchEvent;
  const adapter = createObserverAdapter({ createSession: (_change, options) => {
    onWatchEvent = options.onWatchEvent;
    return fake.session;
  } });
  try {
    await adapter.init({ room: "main", admin: validPin, engineVersion: validEngine });
    onWatchEvent({ event: "round_watch_event", watch: { id: "w" } });
    assert.equal(pushed.length, 1);
    assert.equal(pushed[0].event, "round_watch_event");
    assert.equal(pushed[0].status.mode, "observer");
    adapter.close();
    onWatchEvent({ event: "round_watch_event", watch: { id: "w" } });
    assert.equal(pushed.length, 1);
  } finally {
    if (previous === undefined) delete globalThis.__spireWatchEvent;
    else globalThis.__spireWatchEvent = previous;
  }
});

test("observer status includes verified updates and peers still draining across engine versions", async () => {
  const fake = makeFakeSession();
  const adapter = createObserverAdapter({ createSession: () => fake.session });
  await adapter.init({ room: "main", admin: validPin, engineVersion: validEngine });
  const targetVersion = "c".repeat(64);
  fake.setState({
    engineMismatch: true,
    engineUpdate: { status: "update_available", targetVersion },
    updatingPeers: { worker: targetVersion },
  });
  const status = adapter.status();
  assert.deepEqual(status.engineUpdate, { status: "update_available", targetVersion });
  assert.deepEqual(status.updatingPeers, { worker: targetVersion });
  assert.equal(status.connection.readyPeerCount, 0);
  assert.equal(status.canSign, false);
  assert.equal(status.workers, 0);
});

test("observer adapter init enforces required pins and rejects unknown keys", async () => {
  const adapter = createObserverAdapter({ createSession: () => makeFakeSession().session });
  await assert.rejects(() => adapter.init({ room: "test", admin: validPin, engineVersion: validEngine, extra: true }),
    /Unexpected observer configuration keys: extra/);
  await assert.rejects(() => adapter.init({ room: "bad room!", admin: validPin, engineVersion: validEngine }), /1-64 letters/);
  await assert.rejects(() => adapter.init({ room: "test", engineVersion: validEngine }), /Ed25519 public key/);
  await assert.rejects(() => adapter.init({ room: "test", admin: validPin }), /expected engine version/);
  await adapter.init({ room: "test", admin: validPin, engineVersion: validEngine });
});

test("observer adapter scrubs invite credentials from errors and status", async () => {
  const secret = validInvite;
  assert.equal(
    sanitizeObserverMessage(`Failed ws://127.0.0.1:8787/rooms/main?invite=${secret}&foo=1`, secret),
    "Failed ws://127.0.0.1:8787/rooms/main?invite=[redacted]&foo=1",
  );
  const fake = makeFakeSession({
    connect: async (input) => {
      throw new Error(`WebSocket failed for ws://127.0.0.1/rooms/${input.room}?invite=${input.invite}`);
    },
  });
  const adapter = createObserverAdapter({
    createSession: () => fake.session,
    now: () => 123456,
  });
  await assert.rejects(
    () => adapter.init({ room: "private-room", admin: validPin, engineVersion: validEngine, invite: secret }),
    (err) => !err.message.includes(secret) && err.message.includes("[redacted]"),
  );
  const status = adapter.status();
  assert.equal(status.initialized, false);
  assert.equal(JSON.stringify(status).includes(secret), false);
  assert.match(status.error, /\[redacted\]/);
});

test("observer adapter exposes plain serializable status, replica, analytics, and close", async () => {
  const fake = makeFakeSession();
  const adapter = createObserverAdapter({
    createSession: (_onChange, opts) => {
      assert.equal(opts.mode, "observer");
      assert.equal(typeof opts.onWatchEvent, "function");
      return fake.session;
    },
    now: () => 1_700_000_000_000,
  });
  assert.throws(() => adapter.replica(), /not initialized/);
  await assert.rejects(() => adapter.loadAnalytics("c".repeat(64)), /not initialized/);

  const initial = await adapter.init({
    room: "obs-room",
    admin: validPin,
    engineVersion: validEngine,
    invite: validInvite,
  });
  assert.equal(initial.schemaVersion, 1);
  assert.equal(initial.mode, "observer");
  assert.equal(initial.initialized, true);
  assert.equal(initial.room, "obs-room");
  assert.equal(initial.publicKey, validPin);
  assert.equal(initial.engineVersion, validEngine);
  assert.equal(initial.workers, 0);
  assert.equal(initial.canSign, false);
  assert.equal(initial.hasBackup, false);
  assert.equal(initial.connection.relayAdmitted, true);
  assert.equal(initial.connection.readyPeerCount, 0);
  assert.equal(initial.connection.receivedSyncBatches, 0);
  assert.equal(JSON.stringify(initial).includes(validInvite), false);

  fake.setState({
    connected: 1,
    readyPeers: ["publisher-1"],
    sync: { requests: 1, sentManifests: 0, sentResults: 0, receivedBatches: 1, lastBatchAt: 1_700_000_000_500 },
    experiments: [{
      manifest: { id: "s:1", series_id: "s", round: 1 },
      lifecycle: { status: "active", revision: 0 },
      results: [{ chunk_index: 0, digest: "d".repeat(64) }],
      training: { model_revision: "e".repeat(64) },
      leaseCount: 0,
      modelReady: false,
    }],
  });

  const rep = adapter.replica();
  assert.equal(rep.connection.readyPeerCount, 1);
  assert.equal(rep.connection.receivedSyncBatches, 1);
  assert.equal(rep.experiments.length, 1);
  assert.equal(rep.experiments[0].manifest.id, "s:1");
  assert.equal(rep.experiments[0].training.model_revision, "e".repeat(64));

  await assert.rejects(() => adapter.loadAnalytics("not-hex"), /64 lowercase hex digits/);
  const analytics = await adapter.loadAnalytics("c".repeat(64));
  assert.deepEqual(analytics, { digest: "c".repeat(64), rounds: 1 });
  assert.deepEqual(await adapter.queryRoundProgress({ seriesId: "s1", round: 2 }), {
    status: adapter.status(), ok: true, report: { progress: { seriesId: "s1", round: 2 } },
  });
  assert.deepEqual(await adapter.queryRoundProgress({ seriesId: "", round: 0 }), {
    status: adapter.status(), ok: false, error: { code: "BAD_ARGS", message: "seriesId must be a non-empty string (at most 128 characters)." },
  });
  assert.deepEqual(await adapter.startRoundWatch({ id: "watch-1" }), {
    status: adapter.status(), ok: true, watch: { id: "watch-1" },
  });
  assert.deepEqual(await adapter.cancelRoundWatch({ id: "watch-1", reason: "done" }), {
    status: adapter.status(), ok: true,
  });

  await assert.rejects(
    () => adapter.init({ room: "obs-room", admin: validPin, engineVersion: validEngine }),
    /already initialized/,
  );

  assert.deepEqual(adapter.close(), { closed: true });
  assert.equal(adapter.status().closed, true);
  assert.throws(() => adapter.replica(), /closed/);
});

test("createSession in observer mode enforces all write, signing, compute, and replay guards", async () => {
  const prevLocation = globalThis.location;
  const prevStorage = globalThis.localStorage;
  const prevAddEvent = globalThis.addEventListener;
  const prevFetch = globalThis.fetch;
  const store = new Map();
  globalThis.location = {
    href: "http://127.0.0.1:8787/observer.html",
    origin: "http://127.0.0.1:8787",
    protocol: "http:",
    hostname: "127.0.0.1",
    pathname: "/observer.html",
    search: "",
  };
  globalThis.localStorage = {
    getItem: (key) => store.get(key) ?? null,
    setItem: (key, value) => store.set(key, String(value)),
    removeItem: (key) => store.delete(key),
    clear: () => store.clear(),
  };
  globalThis.addEventListener = () => {};
  globalThis.fetch = async (url) => {
    if (url === "/engine-version.json") {
      return Response.json({ engine_version: validEngine });
    }
    throw new Error(`Unexpected fetch ${url}`);
  };
  try {
    const { createSession } = await import("./session.js");
    const session = createSession(() => {}, { mode: "observer" });
    try {
      await assert.rejects(() => session.start(1), /cannot start compute/);
      await assert.rejects(() => session.launch({}), /cannot launch/);
      await assert.rejects(() => session.extendSeries("s", 1), /cannot add rounds/);
      await assert.rejects(() => session.reserveFinalPanel("s", {}), /cannot reserve/);
      await assert.rejects(() => session.startFinalComparison("s", {}), /cannot start a final comparison/);
      assert.throws(() => session.lifecycle("s:1", "paused"), /cannot publish lifecycle/);
      await assert.rejects(() => session.invite(), /cannot sign invites/);
      await assert.rejects(() => session.importKey(null), /cannot import an admin key/);
      assert.throws(() => session.backup(), /no admin key backup/);
      await assert.rejects(() => session.clearLocalCache(), /cannot clear the local cache/);
      assert.equal(session.replayWorkerStarted(), false);
      await assert.rejects(() => session.inspect("s:1", 0, 101, { mode: "verify" }), /only supports recorded-action playback/);
      await assert.rejects(() => session.inspect("s:1", 0, 101, { mode: "playback" }), /The swarm is unavailable/);
      assert.equal(session.replayWorkerStarted(), false);
      await assert.rejects(
        () => session.connect({ room: "test", admin: validPin, engineVersion: "c".repeat(64) }),
        /Engine version mismatch/,
      );
      assert.equal(store.size, 0, "failed observer connect must not write localStorage");
      assert.equal(session.snapshot().canSign, false);
      assert.equal(session.snapshot().workers, 0);
      assert.equal(session.snapshot().canClearCache, false);
    } finally {
      session.close();
    }
  } finally {
    globalThis.location = prevLocation;
    globalThis.localStorage = prevStorage;
    globalThis.addEventListener = prevAddEvent;
    globalThis.fetch = prevFetch;
  }
});

test("contributor mode keeps loadAnalytics restricted while observer mode does not", async () => {
  const prevLocation = globalThis.location;
  const prevStorage = globalThis.localStorage;
  const prevAddEvent = globalThis.addEventListener;
  const prevFetch = globalThis.fetch;
  globalThis.location = {
    href: "http://127.0.0.1:8787/swarm.html",
    origin: "http://127.0.0.1:8787",
    protocol: "http:",
    hostname: "127.0.0.1",
    pathname: "/swarm.html",
    search: "",
  };
  globalThis.localStorage = {
    getItem: () => null,
    setItem: () => {},
    removeItem: () => {},
    clear: () => {},
  };
  globalThis.addEventListener = () => {};
  globalThis.fetch = async () => Response.json({ engine_version: validEngine });
  try {
    // Bust module cache so top-level workerInvite evaluates against /swarm.html.
    const { createSession } = await import(`./session.js?contributor=${Date.now()}`);
    const contributor = createSession(() => {});
    const observer = createSession(() => {}, { mode: "observer" });
    try {
      await assert.rejects(
        () => contributor.loadAnalytics("c".repeat(64)),
        /Analytics is unavailable in contributor mode/,
      );
      await assert.rejects(
        () => observer.loadAnalytics("c".repeat(64)),
        /Swarm session is not connected/,
      );
    } finally {
      contributor.close();
      observer.close();
    }
  } finally {
    globalThis.location = prevLocation;
    globalThis.localStorage = prevStorage;
    globalThis.addEventListener = prevAddEvent;
    globalThis.fetch = prevFetch;
  }
});

test("research status distinguishes control-only synced peers, signaling loss with direct peer, and offline cache", async () => {
  const fake = makeFakeSession({
    initialState: {
      source: "stale/store-only", // Dashboard source stays stale/store-only with control-only publisher.
    },
  });
  const adapter = createObserverAdapter({
    createSession: () => fake.session,
    now: () => 1_700_000_001_000,
  });

  await adapter.init({ room: "obs-room", admin: validPin, engineVersion: validEngine });
  assert.equal(adapter.status().connection.state, "relay_only");
  assert.equal(adapter.status().replica.state, "empty");

  // Control-only publisher: compute source is stale/store-only, yet mesh is ready and sync completed.
  fake.setState({
    source: "stale/store-only",
    joined: true,
    connected: 1,
    readyPeers: ["control-pub"],
    applyingSync: false,
    sync: { requests: 1, sentManifests: 0, sentResults: 0, receivedBatches: 1, lastBatchAt: 1_700_000_001_200 },
    experiments: [
      { manifest: { id: "s:1", chunk_count: 4 }, results: [{ chunk_index: 0 }, { chunk_index: 1 }, { chunk_index: 2 }, { chunk_index: 3 }] },
      { manifest: { id: "s:2", chunk_count: 3 }, results: [{ chunk_index: 0 }] },
    ],
  });
  const synced = adapter.status();
  assert.equal(synced.connection.state, "synced");
  assert.equal(synced.replica.state, "synced");
  assert.equal(synced.replica.trackedManifests, 2);
  assert.equal(synced.replica.expectedResultChunks, 7);
  assert.equal(synced.replica.observedResultChunks, 5);
  assert.equal(synced.replica.completedManifests, 1);

  // Signaling drops while direct WebRTC DataChannel stays ready.
  fake.setState({ joined: false, connected: 1, readyPeers: ["control-pub"] });
  const directOnly = adapter.status();
  assert.equal(directOnly.connection.state, "direct_peers_only");
  assert.equal(directOnly.connection.relayAdmitted, false);
  assert.equal(directOnly.connection.readyPeerCount, 1);

  // Direct peer also drops: cached offline records remain distinguished from empty replica.
  fake.setState({ joined: false, connecting: false, connected: 0, readyPeers: [] });
  const offline = adapter.status();
  assert.equal(offline.connection.state, "disconnected");
  assert.equal(offline.replica.state, "cached_offline");

  // Active sync batch in progress.
  fake.setState({ joined: true, connected: 1, readyPeers: ["control-pub"], applyingSync: true });
  assert.equal(adapter.status().connection.state, "syncing");
  assert.equal(adapter.status().replica.state, "syncing");

  assert.deepEqual(deriveObserverCoverage([]), {
    trackedManifests: 0, expectedResultChunks: 0, observedResultChunks: 0, completedManifests: 0,
  });
  assert.equal(deriveObserverConnectionState({ locked: true }, { initialized: true, initializing: false, closed: false, error: "" }), "admission_rejected");
  assert.equal(deriveObserverReplicaState("disconnected", { trackedManifests: 0 }, {}), "empty");
});

test("close during pending init is terminal, never sets initialized, and clears session state", async () => {
  const gate = Promise.withResolvers();
  let closeCalls = 0;
  const fake = makeFakeSession({
    connect: async (input, setState) => {
      await gate.promise;
      setState({
        room: input.room,
        publicKey: input.admin,
        expectedEngineVersion: input.engineVersion,
        otpReady: true,
        joined: true,
      });
    },
  });
  const origClose = fake.session.close;
  fake.session.close = () => {
    closeCalls += 1;
    origClose();
  };
  const adapter = createObserverAdapter({
    createSession: () => fake.session,
    now: () => 1_700_000_002_000,
  });

  const pendingInit = adapter.init({
    room: "race-room",
    admin: validPin,
    engineVersion: validEngine,
    invite: validInvite,
  });
  assert.equal(adapter.status().initializing, true);
  assert.equal(adapter.status().initialized, false);

  // Close while init() is awaiting session.connect().
  assert.deepEqual(adapter.close(), { closed: true });
  assert.equal(adapter.status().closed, true);
  assert.equal(adapter.status().initialized, false);

  // Resolve connect() after close(): init must reject and must NOT flip initialized to true.
  gate.resolve();
  await assert.rejects(() => pendingInit, /Observer session is closed/);

  const finalStatus = adapter.status();
  assert.equal(finalStatus.closed, true);
  assert.equal(finalStatus.initialized, false);
  assert.equal(finalStatus.initializing, false);
  assert.equal(finalStatus.connection.state, "closed");
  assert.equal(JSON.stringify(finalStatus).includes(validInvite), false);
  assert.ok(closeCalls >= 1, "session.close() must be invoked");
});

test("observer queryExperimentPreview delegates proposal resolution to OTP", async () => {
  const fake = makeFakeSession();
  let called;
  fake.session.previewLaunch = async (options) => {
    called = options;
    return { valid: true, published: false, resolved: { rounds: 2 } };
  };
  const adapter = createObserverAdapter({ createSession: () => fake.session });
  await adapter.init({ room: "preview-room", admin: validPin, engineVersion: validEngine });
  const result = await adapter.queryExperimentPreview({ config: { launch_mode: "fresh", init_seed: 1 } });
  assert.equal(result.ok, true);
  assert.equal(result.report.preview.valid, true);
  assert.deepEqual(called.config, { launch_mode: "fresh", init_seed: 1 });
  assert.ok(called.observation);
});

test("observer shared reads redact invite tokens and preserve preview field issues", async () => {
  const fake = makeFakeSession({
    loadAnalytics: async () => { throw new Error(`failed with token ${validInvite}`); },
  });
  fake.session.previewLaunch = async () => {
    const error = new Error(`invalid token ${validInvite}`);
    error.field = "config.rounds";
    throw error;
  };
  const adapter = createObserverAdapter({ createSession: () => fake.session });
  const reads = ["replica", "queryExperimentsList", "queryExperimentShow", "queryExperimentBehavior", "queryRoundsCompare", "queryRoundsCompareInputs", "queryRoundProgress", "startRoundWatch", "cancelRoundWatch", "queryRoundReplay", "queryRoundsAnalyze", "queryExperimentPreview", "loadAnalytics"];
  for (const method of reads) await assert.rejects(async () => adapter[method](...(method === "loadAnalytics" ? ["c".repeat(64)] : [])), /not initialized/);
  await adapter.init({ room: "main", admin: validPin, engineVersion: validEngine, invite: validInvite });
  await assert.rejects(() => adapter.loadAnalytics("c".repeat(64)), (error) => error.message === "failed with token [redacted]");
  const preview = await adapter.queryExperimentPreview();
  assert.deepEqual(preview.error.details.issues, [{ field: "config.rounds", code: "INVALID_LAUNCH_PROPOSAL", message: "invalid token [redacted]" }]);
  assert.equal(preview.error.field, undefined);
  assert.equal(adapter.queryExperimentsList().ok, true);
  assert.equal(adapter.replica().schemaVersion, 1);
  for (const method of ["queryRoundsCompare", "queryRoundsCompareInputs", "queryRoundProgress"]) {
    const result = await adapter[method](null);
    assert.equal(result.status.mode, "observer");
    assert.equal(result.ok, false);
  }
  adapter.close();
  for (const method of reads) await assert.rejects(async () => adapter[method](...(method === "loadAnalytics" ? ["c".repeat(64)] : [])), /closed/);
});

test("observer queryExperimentBehavior cancels in-flight rollup fetches on close", async () => {
  let aborted = false;
  const fake = makeFakeSession({
    initialState: {
      experiments: [{
        manifest: {
          id: "s1:1",
          series_id: "s1",
          round: 1,
          rounds: 1,
          phase: "train",
          ascension: 0,
          character: "ironclad",
          start_seed: 100,
          chunk_size: 1,
          chunk_count: 1,
          model_revision: "1".repeat(64),
          created_at: 1000,
        },
        lifecycle: { status: "active", revision: 0 },
        results: [{ chunk_index: 0, summary: { count: 1, losses: 1 } }],
        training: { model_revision: "2".repeat(64), analytics_revision: "c".repeat(64) },
      }],
    },
    loadAnalytics: async (_digest, opts) => {
      return await new Promise((_resolve, reject) => {
        opts?.signal?.addEventListener("abort", () => {
          aborted = true;
          reject(new Error("aborted on close"));
        }, { once: true });
      });
    },
  });
  const adapter = createObserverAdapter({
    createSession: () => fake.session,
    now: () => 1_700_000_006_000,
  });
  await adapter.init({ room: "beh-room", admin: validPin, engineVersion: validEngine });
  const pending = adapter.queryExperimentBehavior({ seriesId: "s1", fromRound: 1, toRound: 1, timeoutMs: 5000 });
  await new Promise((r) => setTimeout(r, 15));
  adapter.close();
  await assert.rejects(() => pending, /Observer session is closed/);
  assert.equal(aborted, true, "closing observer must abort in-flight rollup fetches");
});

test("observer queryRoundReplay aborts in-flight playback on close", async () => {
  let aborted = false;
  const fake = makeFakeSession({
    initialState: {
      experiments: [{
        manifest: {
          id: "s1:1:eval",
          series_id: "s1",
          round: 1,
          rounds: 1,
          phase: "eval",
          eval_panel: "development",
          ascension: 0,
          character: "ironclad",
          start_seed: 100,
          eval_start_seed: 100,
          eval_runs: 1,
          chunk_size: 1,
          chunk_count: 1,
          model_revision: "1".repeat(64),
          engine_version: validEngine,
          created_at: 1000,
        },
        lifecycle: { status: "active", revision: 0 },
        results: [{ chunk_index: 0, digest: "d".repeat(64), summary: { count: 1, wins: 0, losses: 1, total_floors: 3 } }],
        training: null,
      }],
    },
  });
  fake.session.replayAvailability = () => true;
  fake.session.inspect = (_manifestId, _chunkIndex, _seed, opts) => new Promise((_resolve, reject) => {
    assert.equal(opts.mode, "playback");
    opts?.signal?.addEventListener("abort", () => {
      aborted = true;
      reject(new Error("aborted on close"));
    }, { once: true });
  });
  const adapter = createObserverAdapter({
    createSession: () => fake.session,
    now: () => 1_700_000_006_000,
  });
  await adapter.init({ room: "replay-room", admin: validPin, engineVersion: validEngine });
  const pending = adapter.queryRoundReplay({ seriesId: "s1", round: 1, phase: "eval", seed: 100, timeoutMs: 5000 });
  await new Promise((r) => setTimeout(r, 15));
  adapter.close();
  await assert.rejects(() => pending, /aborted on close|Observer session is closed/);
  assert.equal(aborted, true, "closing observer must abort in-flight replay playback");
});

