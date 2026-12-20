import assert from "node:assert/strict";
import test from "node:test";
import { OtpMesh } from "./otp_mesh.mjs";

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
    apply: async () => {},
    persistSync: () => persisted.promise,
    onChange: () => observations.push(mesh.applyingSync),
  });
  t.after(() => mesh.close());
  receive({ event: "mesh_sync_batch", messages: [{ type: "result" }] });
  await Promise.resolve();
  assert.equal(mesh.applyingSync, true);
  assert.deepEqual(observations, [true]);
  persisted.resolve();
  await mesh.enqueue(() => {}, { notify: false });
  assert.deepEqual(observations, [true, false]);
});

test("chunked sync accumulates into one persistSync batch and resets applyingSync on disconnect", async (t) => {
  let receive;
  const persistedBatches = [];
  const applied = [];
  const mesh = new OtpMesh({
    controlVm: {
      onEvent(listener) { receive = listener; return () => {}; },
      async controlCall() {},
    },
    hello: { peer_id: "local" },
    url: "ws://localhost/room",
    apply: async (msg, cache) => {
      applied.push(msg.id);
      cache?.messages.push(msg);
    },
    persistSync: async (batch) => {
      persistedBatches.push(batch.map((m) => m.id));
    },
    onChange: () => {},
  });
  t.after(() => mesh.close());

  receive({ event: "mesh_sync_chunk", remote_id: "p1", messages: [{ id: 1 }, { id: 2 }] });
  receive({ event: "mesh_sync_batch", remote_id: "p1", messages: [{ id: 3 }] });
  await mesh.enqueue(() => {}, { notify: false });
  assert.deepEqual(applied, [1, 2, 3]);
  assert.deepEqual(persistedBatches, [[1, 2, 3]]);
  assert.equal(mesh.applyingSync, false);

  // Interrupted sync: chunk arrives then peer closes without mesh_sync_batch.
  receive({ event: "mesh_sync_chunk", remote_id: "p2", messages: [{ id: 4 }] });
  receive({ event: "mesh_peer_closed", remote_id: "p2" });
  await mesh.enqueue(() => {}, { notify: false });
  assert.deepEqual(persistedBatches, [[1, 2, 3], [4]]);
  assert.equal(mesh.applyingSync, false);
});
