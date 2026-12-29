import assert from "node:assert/strict";
import test from "node:test";
import { OtpMesh } from "./otp_mesh.mjs";

test("relays update callbacks and tracks updating peers outside the ready mesh", async (t) => {
  let receive;
  const events = [];
  const mesh = new OtpMesh({
    controlVm: {
      onEvent(listener) { receive = listener; return () => {}; },
      controlCast(request) { events.push(request); },
      async controlCall(request, options) { events.push([request[0], options?.timeoutMs]); },
    },
    hello: { peer_id: "local" },
    url: "ws://localhost/rooms/test",
    onEngineUpdate: (notice) => events.push(notice),
    onEngineMismatch: (peerId) => events.push(["mismatch", peerId]),
    onReconnected: () => events.push(["reconnected"]),
  });
  t.after(() => mesh.close());
  receive({ event: "mesh_engine_mismatch", remote_id: "old" });
  receive({ event: "mesh_engine_update", from: "old", engine_version: "new", updating: true });
  receive({ event: "mesh_state", state: { joined: true, ready: [], updatingPeers: { old: "new" } } });
  receive({ event: "mesh_reconnected" });
  const peers = mesh.updatingPeers();
  delete peers.old;
  assert.deepEqual(mesh.updatingPeers(), { old: "new" });
  assert.equal(mesh.ready.size, 0);
  mesh.announceEngineUpdate("new");
  await mesh.flush();
  assert.deepEqual(events, [
    ["mesh_open", 15_000],
    ["mismatch", "old"],
    { engineVersion: "new", from: "old", updating: true },
    ["reconnected"],
    ["mesh_announce_engine_update", "new", true],
    ["mesh_flush", 5000],
  ]);
  receive({ event: "mesh_state", state: { joined: true, ready: [] } });
  assert.deepEqual(mesh.updatingPeers(), {});
});

test("combining local and remote compute does not change subsequent mesh snapshots", (t) => {
  let receive;
  const mesh = new OtpMesh({
    controlVm: {
      onEvent(listener) { receive = listener; return () => {}; },
      async controlCall() {},
    },
    hello: { peer_id: "local" },
    url: "ws://localhost/room",
  });
  t.after(() => mesh.close());
  const remote = { peerId: "remote", workers: 2, slotSimsPerSec: [2, 3] };
  const local = { peerId: "local", workers: 1, slotSimsPerSec: [4] };
  receive({ event: "mesh_state", state: { joined: true, computePeers: [remote] } });

  for (let index = 0; index < 50; index++) {
    const peers = mesh.computePeers();
    peers.unshift(local);
    assert.deepEqual(peers, [local, remote]);
    assert.equal(peers.reduce((sum, peer) => sum + peer.workers, 0), 3);
    assert.equal(peers.flatMap((peer) => peer.slotSimsPerSec).reduce((sum, rate) => sum + rate, 0), 9);
  }
  assert.deepEqual(mesh.computePeers(), [remote]);
});

test("metadata application is observable until the incoming batch is persisted", async (t) => {
  const persisted = Promise.withResolvers();
  let receive;
  const observations = [];
  const mesh = new OtpMesh({
    controlVm: {
      onEvent(listener) { receive = listener; return () => {}; },
      async controlCall() {},
    },
    hello: { peer_id: "local" },
    url: "ws://localhost/room",
    persistSync: () => persisted.promise,
    onChange: () => observations.push(mesh.applyingSync),
  });
  t.after(() => mesh.close());
  mesh.cacheSync("p1", [{ type: "result" }]);
  receive({ event: "mesh_sync_batch", remote_id: "p1" });
  assert.equal(mesh.applyingSync, true);
  persisted.resolve();
  await mesh.enqueue(() => {}, { notify: false });
  assert.deepEqual(observations, [false]);
});

test("chunked sync accumulates into one persistSync batch and resets applyingSync on disconnect", async (t) => {
  let receive;
  const persistedBatches = [];
  const mesh = new OtpMesh({
    controlVm: {
      onEvent(listener) { receive = listener; return () => {}; },
      async controlCall() {},
    },
    hello: { peer_id: "local" },
    url: "ws://localhost/room",
    persistSync: async (batch) => {
      persistedBatches.push(batch.map((m) => m.id));
    },
    onChange: () => {},
  });
  t.after(() => mesh.close());

  mesh.cacheSync("p1", [{ id: 1 }, { id: 2 }]);
  mesh.cacheSync("p1", [{ id: 3 }]);
  receive({ event: "mesh_sync_batch", remote_id: "p1" });
  await mesh.enqueue(() => {}, { notify: false });
  assert.deepEqual(persistedBatches, [[1, 2, 3]]);
  assert.equal(mesh.applyingSync, false);

  // Interrupted sync: chunk arrives then peer closes without mesh_sync_batch.
  mesh.cacheSync("p2", [{ id: 4 }]);
  receive({ event: "mesh_peer_closed", remote_id: "p2" });
  await mesh.enqueue(() => {}, { notify: false });
  assert.deepEqual(persistedBatches, [[1, 2, 3], [4]]);
  assert.equal(mesh.applyingSync, false);
});

test("mesh disconnect events are not relayed to PeerBlobs", (t) => {
  let receive;
  const disconnects = [];
  const mesh = new OtpMesh({
    controlVm: {
      onEvent(listener) { receive = listener; return () => {}; },
      async controlCall() {},
    },
    hello: { peer_id: "local" },
    url: "ws://localhost/room",
    blobs: { disconnect: (peer) => disconnects.push(peer) },
  });
  t.after(() => mesh.close());
  receive({ event: "mesh_peer_closed", remote_id: "p2" });
  assert.deepEqual(disconnects, []);
  assert.equal("disconnectPeer" in mesh, false);
});

test("presence publication is an explicit cast with no periodic timer", (t) => {
  let receive;
  const casts = [];
  let intervals = 0;
  const originalSetInterval = globalThis.setInterval;
  globalThis.setInterval = (...args) => { intervals++; return originalSetInterval(...args); };
  t.after(() => { globalThis.setInterval = originalSetInterval; });
  const mesh = new OtpMesh({
    controlVm: {
      onEvent(listener) { receive = listener; return () => {}; },
      controlCast(request) { casts.push(request); },
      async controlCall() {},
    },
    hello: { peer_id: "local" },
    url: "ws://localhost/room",
  });
  t.after(() => mesh.close());
  mesh.publishPresence();
  assert.equal(intervals, 0);
  assert.deepEqual(casts, [["mesh_publish_presence"]]);
  assert.equal(typeof receive, "function");
});
