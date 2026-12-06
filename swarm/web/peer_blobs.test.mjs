import assert from "node:assert/strict";
import test from "node:test";
import { sha256 } from "./blobs.mjs";
import { blobPartBytes } from "./protocol.mjs";
import { PeerBlobs } from "./peer_blobs.mjs";

function sources(...ids) {
  const sent = [];
  const peers = ids.map((id) => ({
    channel: { readyState: "open", send: (text) => sent.push([id, JSON.parse(text)]) },
  }));
  return { sent, peers };
}

function part(transfers, peer, digest, index, parts, bytes) {
  transfers.receive(peer, { type: "blob_part", digest, index, parts, data: bytes.toBase64() });
}

test("a short prefetch deadline leaves a shared interactive download running", async (t) => {
  t.mock.timers.enable({ apis: ["setTimeout"] });
  const bytes = new Uint8Array([42]);
  const digest = await sha256(bytes);
  const { sent, peers } = sources("a");
  const transfers = new PeerBlobs({
    async getBlob() {},
    async putBlob(download) { assert.deepEqual(download, bytes); },
  }, () => peers, () => true);
  t.after(() => transfers.close());

  const prefetch = transfers.get(digest, { startTimeoutMs: 15_000 });
  const expired = assert.rejects(prefetch, /Waiting for peer blob/);
  const interactive = transfers.get(digest);
  await Promise.resolve();
  assert.equal(sent.length, 1);
  t.mock.timers.tick(15_000);
  await expired;

  part(transfers, peers[0], digest, 0, 1, bytes);
  assert.deepEqual(await interactive, bytes);
  const afterDownload = sent.length;
  t.mock.timers.tick(60_000);
  assert.equal(sent.length, afterDownload);
});

test("a prefetch that gets a first part keeps the normal transfer deadline", async (t) => {
  t.mock.timers.enable({ apis: ["setTimeout"] });
  const bytes = new Uint8Array(blobPartBytes * 8 + 1);
  const digest = await sha256(bytes);
  const { peers } = sources("a");
  const transfers = new PeerBlobs({ async getBlob() {}, async putBlob() {} }, () => peers, () => true);
  t.after(() => transfers.close());
  const transfer = transfers.get(digest, { startTimeoutMs: 15_000 });
  await Promise.resolve();

  for (let index = 0; index < 9; index++) {
    t.mock.timers.tick(1900);
    part(transfers, peers[0], digest, index, 9, bytes.subarray(index * blobPartBytes, (index + 1) * blobPartBytes));
  }
  assert.deepEqual(await transfer, bytes);
});

test("a digest rotates only after a stall or the serving peer disconnects", async (t) => {
  t.mock.timers.enable({ apis: ["setTimeout"] });
  const bytes = new Uint8Array(blobPartBytes * 2 + 1).fill(42);
  const digest = await sha256(bytes);
  const { peers, sent } = sources("a", "b", "c");
  const [a, b, c] = peers;
  const recipients = () => sent.map(([id]) => id);
  const transfers = new PeerBlobs({ async getBlob() {}, async putBlob() {} }, () => peers, () => true);
  t.after(() => transfers.close());
  const download = transfers.get(digest);
  await Promise.resolve();
  assert.deepEqual(recipients(), ["a"]);

  const deliver = (peer, index) => part(transfers, peer, digest, index, 3,
    bytes.subarray(index * blobPartBytes, (index + 1) * blobPartBytes));
  t.mock.timers.tick(1900);
  deliver(a, 0);
  t.mock.timers.tick(1900);
  deliver(a, 1);
  t.mock.timers.tick(1999);
  assert.deepEqual(recipients(), ["a"]);
  deliver(c, 0);
  t.mock.timers.tick(1);
  assert.deepEqual(recipients(), ["a", "b"]);
  deliver(a, 2);
  deliver(b, 0);
  b.channel.readyState = "closed";
  transfers.disconnect(b);
  assert.deepEqual(recipients(), ["a", "b", "c"]);
  deliver(b, 1);
  deliver(c, 1); // The unsolicited part from c did not start a stream.
  for (const index of [0, 1, 2]) deliver(c, index);
  assert.deepEqual(await download, bytes);
  t.mock.timers.tick(60_000);
  assert.deepEqual(recipients(), ["a", "b", "c"]);
});
