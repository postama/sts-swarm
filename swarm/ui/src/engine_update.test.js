import assert from "node:assert/strict";
import test from "node:test";
import { consumeRejoinWorkers, clearStaleAttempt, fetchEngineMetadata, persistReloadAttempt, readReloadAttempt } from "./engine_update.js";

const current = "a".repeat(64);
const target = "b".repeat(64);

function storage(initial = {}) {
  const values = new Map(Object.entries(initial));
  return {
    getItem: (key) => values.get(key) ?? null,
    setItem: (key, value) => values.set(key, value),
    removeItem: (key) => values.delete(key),
    values,
  };
}

test("engine metadata fetch is uncached", async (t) => {
  const fetch = t.mock.method(globalThis, "fetch", async () => ({ ok: true, json: async () => ({ engine_version: target }) }));
  assert.deepEqual(await fetchEngineMetadata(), { engine_version: target });
  assert.deepEqual(fetch.mock.calls[0].arguments, ["/engine-version.json", { cache: "no-store" }]);
});

test("stores reload records and consumes rejoin workers after a version change", () => {
  const saved = storage();
  assert.equal(persistReloadAttempt(saved, current, target, 3), true);
  assert.equal(persistReloadAttempt(saved, current, target, 3), true);
  assert.deepEqual(readReloadAttempt(saved), { from: current, to: target });
  assert.equal(consumeRejoinWorkers(saved, current), null);
  assert.equal(consumeRejoinWorkers(saved, target), 3);
  assert.equal(consumeRejoinWorkers(saved, target), null);
});

test("storage errors block reload and a new loaded engine clears stale attempts", () => {
  const blocked = { getItem: () => null, setItem: () => { throw new Error("denied"); } };
  assert.equal(persistReloadAttempt(blocked, current, target, 2), false);
  const saved = storage({ "spire-engine-update-attempt": JSON.stringify({ from: current, to: target }) });
  clearStaleAttempt(saved, "c".repeat(64));
  assert.equal(saved.values.has("spire-engine-update-attempt"), false);
});

for (const eventFirst of [true, false]) {
  test(`busy compute persists and flushes before reload (broadcast event first: ${eventFirst})`, async (t) => {
    const { setImmediate } = await import("node:timers/promises");
    const { createCompute } = await import("./compute.js");
    const digest = "c".repeat(64);
    t.mock.method(globalThis, "fetch", async () => ({ ok: true, json: async () => ({ engine_version: current, rust_wasm_sha256: digest }) }));
    const runResult = Promise.withResolvers();
    const publishAck = Promise.withResolvers();
    const flushGate = Promise.withResolvers();
    const calls = [];
    const listeners = new Set();
    const controlVm = {
      onEvent(listener) { listeners.add(listener); return () => listeners.delete(listener); },
      async controlCall([command]) {
        calls.push(command);
        if (command === "scheduler_slot_complete") return publishAck.promise;
        return { ok: true };
      },
      controlCast([command]) { calls.push(command); },
    };
    const mesh = {
      applyingSync: false,
      computePeers() { return []; },
      broadcast() { calls.push("mesh_broadcast"); },
      publishPresence() { calls.push("mesh_publish_presence"); },
      flush() { calls.push("mesh_flush"); return flushGate.promise; },
    };
    const run = { state: { manifest: { id: "series:1" }, lifecycle: {}, results: new Map() }, modelBytes: new Uint8Array(), executed: [] };
    const compute = createCompute({
      count: 1, peerId: "worker", controlVm, expectedEngineVersion: current,
      runs: new Map([["series:1", run]]), room: () => mesh,
      localStore: { async putBlob() { calls.push("persist_blob"); return digest; } },
      async flushResults() { calls.push("persist_result"); },
      onChange() {}, onError: assert.ifError,
      loadExperience: async () => ({ TacticalExperience: class {
        async attest() { return { engineVersion: current, wasmSha256: digest }; }
        run() { return runResult.promise; }
        close() {}
      } }),
    });
    t.after(() => compute.close());
    const emit = (event) => { for (const listener of listeners) listener(event); };
    await compute.boot();
    emit({ event: "slot_start", slot: 0, manifest_id: "series:1", chunk_index: 0 });
    await compute.drain();
    runResult.resolve({ bytes: new Uint8Array(), summary: { count: 1 } });
    await setImmediate();
    const result = { type: "result", manifest_id: "series:1", chunk_index: 0, digest };
    if (eventFirst) emit({ event: "scheduler_broadcast", message: result });
    publishAck.resolve({ ok: true, broadcasted: true });
    if (!eventFirst) emit({ event: "scheduler_broadcast", message: result });
    await setImmediate();
    assert.equal(compute.isDrained(), false);
    assert.deepEqual(calls.slice(-4), ["persist_result", "mesh_broadcast", "mesh_publish_presence", "mesh_flush"]);
    flushGate.resolve();
    await setImmediate();
    assert.equal(compute.isDrained(), true);
    calls.push("reload");
    assert.deepEqual(calls.slice(-5), ["persist_result", "mesh_broadcast", "mesh_publish_presence", "mesh_flush", "reload"]);
  });
}
