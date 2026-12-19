import test from "node:test";
import assert from "node:assert/strict";
import { sha256 } from "./blobs.mjs";
import { PeerBlobs } from "./peer_blobs.mjs";

test("a verified download reports cache quota failure and can be retried", async () => {
  const bytes = new Uint8Array([1, 2, 3]);
  const digest = await sha256(bytes);
  let onEvent;
  let finish;
  let full = true;
  let stored;
  const peer = { remoteId: "contributor", channel: { readyState: "open", send() {} } };
  const local = {
    getBlob: async () => stored,
    async putBlob(value) {
      if (full) throw new DOMException("Browser storage quota reached.", "QuotaExceededError");
      stored = value;
    },
  };
  const controlVm = {
    onEvent(handler) { onEvent = handler; },
    async cast(_target, [operation]) {
      if (operation === "complete") finish("ok");
    },
    async call(_target, [operation]) {
      if (operation !== "fetch") return;
      const response = Promise.withResolvers();
      finish = response.resolve;
      onEvent({ event: "blob_request", peer_id: peer.remoteId, digest });
      blobs.receive(peer, { type: "blob_part", digest, parts: 1, index: 0, data: bytes.toBase64() });
      return response.promise;
    },
  };
  const blobs = new PeerBlobs(local, () => [peer], () => true, { controlVm });
  await assert.rejects(blobs.get(digest), { name: "QuotaExceededError" });
  assert.equal(stored, undefined);
  full = false;
  assert.deepEqual(await blobs.get(digest), bytes);
  assert.deepEqual(await blobs.get(digest), bytes);
  blobs.close();
});
