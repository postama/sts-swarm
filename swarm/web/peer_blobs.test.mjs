import assert from "node:assert/strict";
import test from "node:test";
import { sha256 } from "./blobs.mjs";
import { blobPartBytes } from "./protocol.mjs";
import { PeerBlobs } from "./peer_blobs.mjs";

test("a short prefetch deadline leaves a shared interactive download running", async (t) => {
  t.mock.timers.enable({ apis: ["setTimeout", "setInterval"] });
  const bytes = new Uint8Array([42]);
  const digest = await sha256(bytes);
  const sent = [];
  const transfers = new PeerBlobs({
    async getBlob() {},
    async putBlob(download) { assert.deepEqual(download, bytes); },
  }, (message) => sent.push(message), () => true);
  t.after(() => transfers.close());

  const prefetch = transfers.get(digest, { startTimeoutMs: 15_000 });
  const expired = assert.rejects(prefetch, /Waiting for peer blob/);
  const interactive = transfers.get(digest);
  await Promise.resolve();
  assert.equal(sent.length, 1);
  t.mock.timers.tick(15_000);
  await expired;

  transfers.receive({}, { type: "blob_part", digest, index: 0, parts: 1, data: bytes.toBase64() });
  assert.deepEqual(await interactive, bytes);
  const afterDownload = sent.length;
  t.mock.timers.tick(60_000);
  assert.equal(sent.length, afterDownload);
});

test("a prefetch that gets a first part keeps the normal transfer deadline", async (t) => {
  t.mock.timers.enable({ apis: ["setTimeout", "setInterval"] });
  const bytes = new Uint8Array(blobPartBytes + 1);
  const digest = await sha256(bytes);
  const transfers = new PeerBlobs({ async getBlob() {}, async putBlob() {} }, () => {}, () => true);
  t.after(() => transfers.close());
  const transfer = transfers.get(digest, { startTimeoutMs: 15_000 });
  await Promise.resolve();

  const peer = {};
  transfers.receive(peer, { type: "blob_part", digest, index: 0, parts: 2, data: bytes.subarray(0, blobPartBytes).toBase64() });
  t.mock.timers.tick(16_000);
  transfers.receive(peer, { type: "blob_part", digest, index: 1, parts: 2, data: bytes.subarray(blobPartBytes).toBase64() });
  assert.deepEqual(await transfer, bytes);
});
