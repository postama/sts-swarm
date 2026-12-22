import assert from "node:assert/strict";
import { test } from "node:test";
import {
  createObserverAdapter,
  observerMethods,
  observerSchemaVersion,
  sanitizeObserverMessage,
  validateObserverConfig,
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
      loadAnalytics: async (digest) => {
        calls.push(["loadAnalytics", digest]);
        if (overrides.loadAnalytics) return overrides.loadAnalytics(digest);
        return { digest, rounds: 1 };
      },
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
      assert.deepEqual(opts, { mode: "observer" });
      return fake.session;
    },
  });
  assert.equal(Object.isFrozen(adapter), true);
  assert.deepEqual(Object.keys(adapter), [...observerMethods]);
  for (const forbidden of ["session", "start", "stop", "publish", "launch", "lifecycle", "invite", "importKey", "backup", "clearLocalCache", "inspect", "eval"]) {
    assert.equal(Object.hasOwn(adapter, forbidden), false);
    assert.equal(adapter[forbidden], undefined);
  }
});

test("validateObserverConfig enforces required pins and rejects unknown keys", () => {
  assert.throws(() => validateObserverConfig(null), /plain object/);
  assert.throws(() => validateObserverConfig([]), /plain object/);
  assert.throws(() => validateObserverConfig({
    room: "test", admin: validPin, engineVersion: validEngine, extra: true,
  }), /Unexpected observer configuration keys: extra/);
  assert.throws(() => validateObserverConfig({
    admin: validPin, engineVersion: validEngine,
  }), /requires a room name/);
  assert.throws(() => validateObserverConfig({
    room: "bad room!", admin: validPin, engineVersion: validEngine,
  }), /1-64 letters/);
  assert.throws(() => validateObserverConfig({
    room: "test", engineVersion: validEngine,
  }), /Ed25519 public key/);
  assert.throws(() => validateObserverConfig({
    room: "test", admin: "ABCDEF".padEnd(64, "0"), engineVersion: validEngine,
  }), /Ed25519 public key/);
  assert.throws(() => validateObserverConfig({
    room: "test", admin: validPin,
  }), /expected engine version/);
  assert.throws(() => validateObserverConfig({
    room: "test", admin: validPin, engineVersion: validEngine, signaling: "http://127.0.0.1:8787",
  }), /ws:\/\/ or wss:\/\//);
  assert.throws(() => validateObserverConfig({
    room: "test", admin: validPin, engineVersion: validEngine, signaling: "ws://user:pass@127.0.0.1:8787",
  }), /without embedded credentials/);
  assert.throws(() => validateObserverConfig({
    room: "test", admin: validPin, engineVersion: validEngine, ice: "{}",
  }), /JSON array/);
  assert.throws(() => validateObserverConfig({
    room: "test", admin: validPin, engineVersion: validEngine, invite: "   ",
  }), /non-empty token string/);
  assert.throws(() => validateObserverConfig({
    room: "test", admin: validPin, engineVersion: validEngine, invite: "bad token",
  }), /non-empty token string/);

  const validated = validateObserverConfig({
    room: "obs_room",
    admin: validPin,
    engineVersion: validEngine,
    signaling: "ws://127.0.0.1:8787",
    invite: validInvite,
  });
  assert.deepEqual(validated, {
    room: "obs_room",
    admin: validPin,
    engineVersion: validEngine,
    signaling: "ws://127.0.0.1:8787",
    ice: "",
    invite: validInvite,
  });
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
      assert.deepEqual(opts, { mode: "observer" });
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
  assert.equal(initial.schemaVersion, observerSchemaVersion);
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
      await assert.rejects(() => session.inspect("s:1", 0, 101), /does not support replay/);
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


