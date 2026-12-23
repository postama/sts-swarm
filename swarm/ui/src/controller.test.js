import assert from "node:assert/strict";
import test from "node:test";
import { exportBackup, keyStorage, strictRoomCredentials } from "./authority.js";
import {
  controllerMethods,
  createControllerAdapter,
  validateControllerConfig,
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
  assert.deepEqual(Object.keys(adapter).sort(), [...controllerMethods].sort());
  for (const forbidden of [
    "invite", "importKey", "backup", "clearLocalCache",
    "reserveFinalPanel", "startFinalComparison", "lifecycle", "start", "stop",
  ]) {
    assert.equal(Object.hasOwn(adapter, forbidden), false, `forbidden method ${forbidden} must not exist`);
  }
});

test("validateControllerConfig enforces required pins and rejects unknown keys or invites", () => {
  const valid = validateControllerConfig({
    room: "main",
    admin: PUB_A,
    engineVersion: ENG_A,
    authorizedSeries: ["s2", "s1", "s2"],
  });
  assert.deepEqual(valid.authorizedSeries, ["s1", "s2"]);
  assert.throws(
    () => validateControllerConfig({ room: "main", admin: PUB_A, engineVersion: ENG_A, invite: "secret" }),
    /Unexpected controller configuration keys: invite/,
  );
  assert.throws(
    () => validateControllerConfig({ room: "main", admin: "bad", engineVersion: ENG_A }),
    /Ed25519 public key/,
  );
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
