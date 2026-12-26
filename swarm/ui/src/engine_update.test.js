import assert from "node:assert/strict";
import { setImmediate } from "node:timers/promises";
import test from "node:test";
import { OtpMesh } from "../../web/otp_mesh.mjs";
import { createCompute } from "./compute.js";
import { consumeRejoinWorkers, createEngineUpdateController } from "./engine_update.js";

const current = "a".repeat(64);
const deployed = "b".repeat(64);
const digest = "c".repeat(64);
const notice = { engineVersion: deployed, from: "new-peer", updating: false };
const metadata = (engine_version) => ({ engine_version, rust_wasm_sha256: digest });

function storage() {
  const values = new Map();
  return {
    getItem: (key) => values.get(key),
    setItem: (key, value) => values.set(key, value),
    removeItem: (key) => values.delete(key),
  };
}

function harness(overrides = {}) {
  const calls = [];
  const saved = overrides.storage ?? storage();
  const update = createEngineUpdateController({
    currentVersion: current, fetchEngineVersion: async () => metadata(deployed),
    autoReload: true, storage: saved,
    announce: (version) => calls.push(["announce", version]),
    beginDrain: () => calls.push(["drain"]),
    flushBeforeReload: async () => calls.push(["flush"]),
    reload: () => calls.push(["reload"]),
    onChange: () => {}, onError: assert.ifError, isIdle: () => true, isClosed: () => false,
    getWorkers: () => 2,
    ...overrides,
  });
  return { update, calls, saved };
}

test("an idle reconnect fetches uncached deployed metadata and reloads only once", async (t) => {
  const fetch = t.mock.method(globalThis, "fetch", async () => ({
    ok: true, json: async () => metadata(deployed),
  }));
  const { update, calls } = harness({ fetchEngineVersion: undefined });
  await Promise.all([update.onReconnect(), update.onNotice(notice), update.onEngineMismatch()]);
  assert.equal(fetch.mock.callCount(), 1);
  assert.deepEqual(fetch.mock.calls[0].arguments, ["/engine-version.json", { cache: "no-store" }]);
  assert.deepEqual(calls, [["announce", deployed], ["drain"], ["flush"], ["reload"]]);
  assert.deepEqual(update.status(), { status: "reloading", targetVersion: deployed });
  await update.onNotice(notice);
  assert.equal(fetch.mock.callCount(), 1);
});

test("UI-only deploys do not drain and unchanged notices are deduplicated", async () => {
  let checks = 0;
  const { update, calls } = harness({ fetchEngineVersion: async () => {
    checks++;
    return metadata(current);
  } });
  await update.onNotice({ engineVersion: current });
  assert.equal(checks, 0);
  await update.onNotice(notice);
  await update.onNotice({ ...notice, updating: true });
  assert.equal(checks, 1);
  await update.onReconnect();
  assert.equal(checks, 2);
  assert.deepEqual(update.status(), { status: "idle", targetVersion: null });
  assert.deepEqual(calls, []);
});

for (const reason of ["notice", "reconnect", "mismatch"]) {
  test(`a ${reason} during an in-flight check gets a fresh deployment read`, async () => {
    const started = Promise.withResolvers();
    const stale = Promise.withResolvers();
    let checks = 0;
    const { update, calls } = harness({ fetchEngineVersion: async () => {
      if (++checks === 1) {
        started.resolve();
        return stale.promise;
      }
      return metadata(deployed);
    } });
    const first = update.onNotice({ engineVersion: "d".repeat(64) });
    await started.promise;
    const next = reason === "notice" ? update.onNotice(notice)
      : reason === "reconnect" ? update.onReconnect()
      : update.onEngineMismatch();
    stale.resolve(metadata(current));
    await Promise.all([first, next]);
    assert.equal(checks, 2);
    assert.deepEqual(calls, [["announce", deployed], ["drain"], ["flush"], ["reload"]]);
  });
}

test("errors and malformed version metadata leave a notice eligible for retry", async () => {
  let checks = 0;
  const { update, calls } = harness({ fetchEngineVersion: async () => {
    if (++checks === 1) throw new Error("offline");
    return checks === 2 ? metadata("malformed") : metadata(deployed);
  } });
  await update.onNotice(notice);
  await update.onNotice(notice);
  assert.deepEqual(calls, []);
  await update.onNotice(notice);
  assert.equal(update.status().status, "reloading");
});

test("headless sessions finish the drain and expose an update without reloading", async () => {
  const { update, calls, saved } = harness({ autoReload: false });
  await update.onNotice(notice);
  assert.deepEqual(update.status(), { status: "update_available", targetVersion: deployed });
  assert.deepEqual(calls, [["announce", deployed], ["drain"], ["flush"]]);
  assert.equal(saved.getItem("spire-engine-update-attempt"), undefined);
});

test("a reload onto the previous engine cannot repeat the same automatic attempt", async () => {
  const first = harness();
  await first.update.onNotice(notice);
  const retry = harness({ storage: first.saved });
  assert.equal(consumeRejoinWorkers(first.saved, current), null);
  await retry.update.onReconnect();
  assert.equal(retry.update.status().status, "reload_blocked");
  assert.deepEqual(retry.calls, [["announce", deployed], ["drain"], ["flush"]]);
  harness({ currentVersion: deployed, storage: first.saved });
  assert.equal(first.saved.getItem("spire-engine-update-attempt"), undefined);
  assert.equal(consumeRejoinWorkers(first.saved, deployed), 2);
  assert.equal(consumeRejoinWorkers(first.saved, deployed), null);
});

test("reload onto a deployment that superseded the announced target restores worker slots", async () => {
  let idle = false;
  const latest = "d".repeat(64);
  const { update, saved } = harness({ isIdle: () => idle });
  await update.onNotice(notice);
  assert.deepEqual(update.status(), { status: "draining", targetVersion: deployed });
  idle = true;
  await update.maybeFinishDrain();
  assert.deepEqual(JSON.parse(saved.getItem("spire-engine-update-attempt")), { from: current, to: deployed });
  assert.equal(consumeRejoinWorkers(saved, latest), 2);
  assert.equal(consumeRejoinWorkers(saved, latest), null);
  harness({ currentVersion: latest, storage: saved });
  assert.equal(saved.getItem("spire-engine-update-attempt"), undefined);
});

for (const eventFirst of [true, false]) {
  test(`busy compute persists and flushes its result before reload (event ${eventFirst ? "first" : "second"})`, async (t) => {
    t.mock.method(globalThis, "fetch", async () => ({
      ok: true, json: async () => metadata(current),
    }));
    const chunk = Promise.withResolvers();
    const reply = Promise.withResolvers();
    const flushed = Promise.withResolvers();
    const events = [];
    const listeners = new Set();
    const emit = (payload) => { for (const listener of listeners) listener(payload); };
    const controlVm = {
      onEvent(listener) { listeners.add(listener); return () => listeners.delete(listener); },
      async controlCall([command]) {
        events.push(command);
        if (command === "scheduler_slot_complete") return reply.promise;
        if (command === "mesh_flush") await flushed.promise;
        return { ok: true };
      },
      controlCast([command, message]) { events.push(message?.type ?? command); },
    };
    const mesh = new OtpMesh({
      controlVm, hello: { peer_id: "worker" }, url: "ws://localhost/rooms/main", rates: () => [],
      onEngineUpdate: (received) => update.onNotice(received),
    });
    t.after(() => mesh.close());
    const run = {
      state: { manifest: { id: "series:1" }, lifecycle: {}, results: new Map() },
      modelBytes: new Uint8Array(), executed: [],
    };
    const compute = createCompute({
      count: 2, peerId: "worker", controlVm, expectedEngineVersion: current,
      runs: new Map([["series:1", run]]), room: () => mesh,
      localStore: { async putBlob() { events.push("persist blob"); return digest; } },
      async acceptResult() { events.push("persist result"); },
      onChange: () => update.maybeFinishDrain(), onError: assert.ifError,
      loadExperience: async () => ({ TacticalExperience: class {
        async attest() { return { engineVersion: current, wasmSha256: digest }; }
        run() { return chunk.promise; }
        close() {}
      } }),
    });
    t.after(() => compute.close());
    const { update, saved } = harness({
      announce: (version) => mesh.announceEngineUpdate(version),
      beginDrain: () => compute.drain(),
      isIdle: () => compute.isDrained(),
      getWorkers: () => compute.count,
      flushBeforeReload: () => mesh.flush(),
      reload: () => events.push("reload"),
    });

    await compute.boot();
    emit({ event: "slot_start", slot: 0, manifest_id: "series:1", chunk_index: 0 });
    emit({ event: "mesh_engine_update", engine_version: deployed, from: "new-peer", updating: false });
    await setImmediate();
    assert.equal(update.status().status, "draining");
    assert.equal(compute.status().inFlightJobs, 1);
    assert.equal(compute.status().slots[1].status, "Draining");
    const duringDrain = events.length;
    compute.schedule();
    assert.equal(events.length, duringDrain);

    chunk.resolve({ bytes: new Uint8Array(), summary: { count: 1 } });
    await setImmediate();
    assert.equal(compute.isDrained(), false);
    const result = { type: "result", manifest_id: "series:1", chunk_index: 0, digest };
    if (!eventFirst) {
      reply.resolve({ ok: true, broadcasted: true });
      await setImmediate();
      assert.equal(compute.isDrained(), false);
    }
    emit({ event: "scheduler_broadcast", message: result });
    await setImmediate();
    assert.equal(compute.isDrained(), false);
    assert.equal(update.status().status, "draining");
    flushed.resolve();
    await setImmediate();
    assert.equal(compute.isDrained(), true);
    assert.equal(update.status().status, "reloading");
    if (eventFirst) reply.resolve({ ok: true, broadcasted: true });
    assert.deepEqual(events.slice(duringDrain), [
      "persist blob", "scheduler_slot_complete", "persist result", "result",
      "mesh_publish_presence", "mesh_flush", "mesh_flush", "reload",
    ]);
    assert.equal(consumeRejoinWorkers(saved, deployed), 2);
  });
}
