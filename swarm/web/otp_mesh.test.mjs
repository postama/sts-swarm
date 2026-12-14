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
