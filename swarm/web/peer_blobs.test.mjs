import test from "node:test";
import assert from "node:assert/strict";
import { sha256 } from "./blobs.mjs";
import { PeerBlobs } from "./peer_blobs.mjs";
import { otpControlVm } from "./otp_bridge.mjs";

const { protocol } = await otpControlVm.controlCall(["status"]);
const protocolVersion = protocol.protocol_version;
const blobPartBytes = protocol.blob_part_bytes;
const maxBlobParts = protocol.max_blob_parts;

const blobPart = (fields) => ({ type: "blob_part", protocol_version: protocolVersion, ...fields });

const turn = () => new Promise(setImmediate);

async function fixture({ quota = false, limits = protocol } = {}) {
  const bytes = new Uint8Array(blobPartBytes + 1).fill(42);
  const digest = await sha256(bytes);
  const requests = [];
  const peers = ["first", "second"].map((remoteId) => ({
    remoteId, channel: { readyState: "open", send() { requests.push(remoteId); } },
  }));
  const calls = [];
  const casts = [];
  let onEvent;
  let stored;
  const controlVm = {
    onEvent(handler) { onEvent = handler; return () => { onEvent = undefined; }; },
    async cast(_target, [operation]) {
      casts.push(operation);
      if (operation === "complete") for (const call of calls.splice(0)) call.resolve("ok");
    },
    async call(_target, [operation]) {
      if (operation === "reset") {
        for (const call of calls.splice(0)) call.resolve("closed");
        return;
      }
      assert.equal(operation, "fetch");
      const call = Promise.withResolvers();
      calls.push(call);
      return call.promise;
    },
  };
  const blobs = new PeerBlobs({
    getBlob: async () => stored,
    async putBlob(value) {
      if (quota) throw new DOMException("Browser storage quota reached.", "QuotaExceededError");
      stored = value;
    },
  }, () => peers, () => true, { controlVm, protocol: limits });
  return {
    blobs, bytes, digest, peers, requests, calls, casts,
    emit: (payload) => onEvent(payload),
    getStored: () => stored,
    request(peer) { onEvent({ event: "blob_request", peer_id: peer.remoteId, digest }); },
    part(peer, index, data = bytes.subarray(index * blobPartBytes, (index + 1) * blobPartBytes)) {
      blobs.receive(peer, blobPart({ digest, parts: 2, index, data: data.toBase64() }));
    },
    timeout() { for (const call of calls.splice(0)) call.resolve("timeout"); },
    allowWrites() { quota = false; },
  };
}

test("shared callers see the same cache failure, then a retry verifies and caches", async () => {
  const { blobs, digest, bytes, peers: [peer], requests, calls, request, part, allowWrites } = await fixture({ quota: true });
  const stages = [];
  const first = blobs.get(digest, { kind: "prefetch" });
  const second = blobs.get(digest, { kind: "replay", onProgress: (status) => stages.push(status) });
  const rejected = Promise.allSettled([first, second]);
  await turn();
  assert.equal(calls.length, 2); // Separate deadlines in OTP, one data stream.
  assert.deepEqual(blobs.activity(), { prefetch: 1, replay: 1 });
  request(peer);
  const firstPart = blobPart({
    digest, parts: 2, index: 0, data: bytes.subarray(0, blobPartBytes).toBase64(),
  });
  const validRequest = { type: "blob_request", protocol_version: protocolVersion, digest };
  const validPart = { ...firstPart };
  const missingIndex = { ...validPart };
  delete missingIndex.index;
  const invalidFrames = [
    { ...validPart, protocol_version: protocolVersion + 1 },
    { ...validPart, extra: true },
    missingIndex,
    { ...validPart, digest: "A".repeat(64) },
    { ...validPart, parts: maxBlobParts + 1 },
    { ...validPart, parts: 0 },
    { ...validPart, parts: 1.5 },
    { ...validPart, index: -1 },
    { ...validPart, index: 2 },
    { ...validPart, data: "A".repeat(Math.ceil(blobPartBytes / 3) * 4 + 1) },
    { ...validPart, data: "_" },
    { ...validPart, data: new Uint8Array(blobPartBytes - 1).toBase64() },
  ];
  for (const invalid of invalidFrames) {
    blobs.receive(peer, invalid);
  }
  blobs.receive(peer, { ...validRequest, protocol_version: protocolVersion + 1 });
  blobs.receive(peer, { ...validRequest, extra: true });
  blobs.receive(peer, { ...validRequest, digest: "A".repeat(64) });
  blobs.receive(peer, { type: "blob_request", protocol_version: protocolVersion });
  assert.equal(stages.at(-1).stage, "requesting");
  part(peer, 1); // Out-of-order parts do not advance progress.
  part(peer, 0);
  blobs.receive(peer, blobPart({ digest, parts: 3, index: 1, data: bytes.subarray(blobPartBytes).toBase64() }));
  part(peer, 0);
  part(peer, 1);
  assert.deepEqual((await rejected).map(({ reason }) => reason?.name), ["QuotaExceededError", "QuotaExceededError"]);
  assert.deepEqual(requests, ["first"]);
  assert.deepEqual(stages.map(({ stage }) => stage),
    ["checking", "waiting", "requesting", "receiving", "receiving", "verifying", "saving"]);
  assert.deepEqual(stages.filter(({ stage }) => stage === "receiving").map(({ received }) => received), [1, 2]);
  assert.deepEqual(blobs.activity(), {});

  allowWrites();
  const retry = blobs.get(digest);
  await turn();
  request(peer);
  part(peer, 0);
  part(peer, 1);
  assert.deepEqual(await retry, bytes);
  const local = [];
  assert.deepEqual(await blobs.get(digest, { onProgress: ({ stage }) => local.push(stage) }), bytes);
  assert.deepEqual(local, ["checking"]);
  assert.deepEqual(requests, ["first", "first"]);
  blobs.close();
});

test("PeerBlobs requires safe positive OTP limits and exposes their byte cap", async () => {
  const { blobs } = await fixture();
  assert.equal(blobs.maxBlobBytes, blobPartBytes * maxBlobParts);
  blobs.close();

  const local = { getBlob: async () => undefined, putBlob: async () => {} };
  const peers = () => [];
  const known = () => true;
  const controlVm = { onEvent: () => () => {}, call: async () => {}, cast: async () => {} };
  for (const invalid of [undefined, {}, { ...protocol, blob_part_bytes: 0 },
    { ...protocol, max_blob_parts: Number.MAX_SAFE_INTEGER + 1 },
    { ...protocol, protocol_version: -1 },
    { ...protocol, blob_part_bytes: Number.MAX_SAFE_INTEGER, max_blob_parts: 2 }]) {
    assert.throws(() => new PeerBlobs(local, peers, known, { controlVm, protocol: invalid }), /limits/);
  }
});

test("small shared limits reject inconsistent streams, decoded overrun, and oversized sends", async () => {
  const limits = { protocol_version: 9, blob_part_bytes: 5, max_blob_parts: 2 };
  const bytes = new Uint8Array(6).fill(7);
  const digest = await sha256(bytes);
  let onEvent;
  const sent = [];
  const reads = [];
  const casts = [];
  const peer = { remoteId: "small", channel: { readyState: "open", send: (value) => sent.push(value) } };
  const controlVm = {
    onEvent(handler) { onEvent = handler; return () => {}; },
    async call(_target, [operation]) {
      if (operation === "reset") return;
      return new Promise((resolve) => { finishFetch = resolve; });
    },
    async cast(_target, [operation]) {
      casts.push(operation);
      if (operation === "complete") finishFetch("ok");
    },
  };
  let finishFetch;
  const sendDigest = "b".repeat(64);
  const stored = new Uint8Array(11);
  const local = {
    getBlob: async (requested) => { reads.push(requested); return requested === sendDigest ? stored : undefined; },
    putBlob: async () => {},
  };
  const blobs = new PeerBlobs(local, () => [peer], () => true,
    { controlVm, protocol: limits });
  assert.equal(blobs.maxBlobBytes, 10);
  for (const frame of [
    { type: "blob_request", protocol_version: 9, digest: sendDigest, extra: true },
    { type: "blob_request", protocol_version: 8, digest: sendDigest },
  ]) blobs.receive(peer, frame);
  assert.deepEqual(reads, []);
  blobs.receive(peer, { type: "blob_request", protocol_version: 9, digest: sendDigest });
  assert.deepEqual(reads, [sendDigest]);
  await turn();
  assert.deepEqual(sent, []);
  const pending = blobs.get(digest);
  await turn();
  onEvent({ event: "blob_request", peer_id: peer.remoteId, digest });
  blobs.receive(peer, { type: "blob_part", protocol_version: 9, digest, index: 0, parts: 2,
    data: bytes.subarray(0, 5).toBase64() });
  assert.deepEqual(casts, ["part_progress"]);
  blobs.receive(peer, { type: "blob_part", protocol_version: 9, digest, index: 1, parts: 1,
    data: Uint8Array.of(8).toBase64() }); // Changed parts count is rejected.
  // A final chunk can have the maximum encoded length while decoding beyond its byte limit.
  blobs.receive(peer, { type: "blob_part", protocol_version: 9, digest, index: 1, parts: 2,
    data: Uint8Array.of(1, 2, 3, 4, 5, 6).toBase64() });
  assert.deepEqual(casts, ["part_progress"]);
  blobs.receive(peer, { type: "blob_part", protocol_version: 9, digest, index: 1, parts: 2,
    data: bytes.subarray(5).toBase64() });
  assert.deepEqual(await pending, bytes);
  assert.deepEqual(casts, ["part_progress", "part_progress", "complete"]);
  blobs.close();
});

test("disconnect rotates progress and canceled waiters stop observing shared transfers", async () => {
  const { blobs, digest, bytes, peers: [first, second], request, part, emit, casts } = await fixture();
  const controller = new AbortController();
  const canceled = [];
  const live = [];
  const abandoned = blobs.get(digest, { signal: controller.signal, onProgress: (status) => canceled.push(status) });
  const rejection = assert.rejects(abandoned, { name: "AbortError" });
  const retained = blobs.get(digest, { onProgress: (status) => live.push(status) });
  await turn();
  request(first);
  part(first, 0);
  controller.abort();
  await rejection;
  emit({ event: "mesh_peer_closed", remote_id: first.remoteId });
  request(second);
  assert.equal(live.at(-1).attempt, 2);
  assert.equal(live.at(-1).received, undefined);
  assert(live.some(({ stage }) => stage === "interrupted"));
  part(first, 1);
  part(second, 0);
  part(second, 1);
  assert.deepEqual(await retained, bytes);
  assert.equal(canceled.at(-1).received, 1);
  assert.equal(canceled.at(-1).attempt, 1);
  assert(!casts.includes("update_peers"));
  assert(!casts.includes("peer_disconnected"));
  blobs.close();
});

test("mesh_peer_closed clears local sends without casting disconnect metadata to BEAM", async () => {
  let onEvent;
  let reads = 0;
  const peer = { remoteId: "sending-peer", channel: { readyState: "open", send() {} } };
  const controlVm = {
    onEvent(handler) { onEvent = handler; return () => {}; },
    async cast(_target, [operation]) { assert.notEqual(operation, "update_peers"); assert.notEqual(operation, "peer_disconnected"); },
    async call() {},
  };
  const blobs = new PeerBlobs({
    async getBlob() {
      reads++;
      return new Promise(() => {});
    },
  }, () => [peer], () => true, { controlVm, protocol });
  const request = { type: "blob_request", protocol_version: protocolVersion, digest: "a".repeat(64) };
  blobs.receive(peer, request);
  blobs.receive(peer, request);
  assert.equal(reads, 1);

  onEvent({ event: "mesh_peer_closed", remote_id: peer.remoteId });
  blobs.receive(peer, request);
  assert.equal(reads, 2);
  blobs.close();
});

test("blob requests use the OTP peer while the UI peer snapshot is pending", async () => {
  const { blobs, digest, peers, requests, emit } = await fixture();
  const [peer] = peers;
  peers.splice(0, 1);
  const previous = globalThis.__spireOtpPeers;
  globalThis.__spireOtpPeers = new Map([[peer.remoteId, peer]]);
  try {
    const pending = blobs.get(digest);
    await turn();
    emit({ event: "blob_request", peer_id: peer.remoteId, digest });
    assert.deepEqual(requests, [peer.remoteId]);
    blobs.close();
    await assert.rejects(pending, /Peer transfers closed/);
  } finally {
    if (previous === undefined) delete globalThis.__spireOtpPeers;
    else globalThis.__spireOtpPeers = previous;
  }
});

test("integrity rejection waits for OTP recovery and reaches all timed-out callers", async () => {
  const { blobs, digest, peers: [peer], request, part, timeout, casts, getStored } = await fixture();
  const stages = [];
  const progress = [];
  const shared = Promise.allSettled([
    blobs.get(digest, { onProgress: (status) => { stages.push(status.stage); progress.push(status); } }),
    blobs.get(digest),
  ]);
  await turn();
  request(peer);
  part(peer, 0);
  part(peer, 1, new Uint8Array([0]));
  while (!casts.includes("hash_mismatch")) await turn();
  assert(!stages.includes("saving"));
  assert.equal(getStored(), undefined);
  request(peer);
  assert.equal(stages.at(-1), "requesting");
  assert.equal(progress.at(-1).attempt, 2);
  timeout();
  assert((await shared).every(({ reason }) => /integrity verification failed/.test(reason.message)));
  assert.deepEqual(blobs.activity(), {});
  blobs.close();
});

test("waiters can cancel before a peer responds and session closure releases the others", async () => {
  const { blobs, digest, requests } = await fixture();
  const controller = new AbortController();
  const canceled = assert.rejects(blobs.get(digest, { signal: controller.signal }), { name: "AbortError" });
  const closed = assert.rejects(blobs.get(digest), /Peer transfers closed/);
  await turn();
  controller.abort();
  await canceled;
  blobs.close();
  await closed;
  assert.deepEqual(requests, []);
  assert.deepEqual(blobs.activity(), {});
});

test("sole holder last behind silent peers succeeds on retry when coordinator preserves probe cursor", async () => {
  const bytes = new Uint8Array(blobPartBytes + 1).fill(7);
  const digest = await sha256(bytes);
  const peers = Array.from({ length: 12 }, (_, idx) => {
    const remoteId = `peer-${String(idx + 1).padStart(2, "0")}`;
    return { remoteId, channel: { readyState: "open", send() { sent.push(remoteId); } } };
  });
  const holder = peers.at(-1);
  const sent = [];
  let onEvent;
  let stored;
  const cursors = new Map();
  let blobs;

  // Simulates OTP BlobCoordinator with cursor preservation across waiter timeouts (8 peers/attempt).
  let pendingCall;
  const controlVm = {
    onEvent(handler) { onEvent = handler; return () => { onEvent = undefined; }; },
    async cast(_target, [operation, _digest]) {
      if (operation === "complete") {
        cursors.delete(digest);
        pendingCall?.resolve("ok");
        pendingCall = undefined;
      }
    },
    async call(_target, [operation, reqDigest]) {
      if (operation === "reset") return;
      assert.equal(operation, "fetch");
      const tried = cursors.get(reqDigest) ?? new Set();
      let probed = 0;
      while (probed < 8) {
        const next = peers.find((p) => !tried.has(p.remoteId));
        if (!next) break;
        tried.add(next.remoteId);
        probed++;
        onEvent({ event: "blob_request", peer_id: next.remoteId, digest: reqDigest });
        if (next.remoteId === holder.remoteId) {
          pendingCall = Promise.withResolvers();
          blobs.receive(holder, blobPart({
            digest: reqDigest, parts: 2, index: 0, data: bytes.subarray(0, blobPartBytes).toBase64(),
          }));
          blobs.receive(holder, blobPart({
            digest: reqDigest, parts: 2, index: 1, data: bytes.subarray(blobPartBytes).toBase64(),
          }));
          return pendingCall.promise;
        }
      }
      cursors.set(reqDigest, tried);
      return "timeout";
    },
  };

  blobs = new PeerBlobs({
    getBlob: async () => stored,
    async putBlob(value) { stored = value; },
  }, () => peers, () => true, { controlVm, protocol });

  await assert.rejects(blobs.get(digest, { startTimeoutMs: 15_000, kind: "prefetch" }), /No peer started/);
  assert.equal(sent.length, 8);
  assert(!sent.includes(holder.remoteId));

  const retrieved = await blobs.get(digest, { startTimeoutMs: 15_000, kind: "prefetch" });
  assert.deepEqual(retrieved, bytes);
  assert.equal(sent.length, 12);
  assert.equal(sent.at(-1), holder.remoteId);
  blobs.close();
});
