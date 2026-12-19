import { sha256 } from "./blobs.mjs";
import { blobPartBytes, encode, maxBlobParts, wireMessage } from "./protocol.mjs";

const transferTimeout = 60_000;
const blobCoordinatorTarget = "spire_swarm_blob_coordinator";

export class PeerBlobs {
  #sending = new Map();
  #otpStreams = new Map();
  #outcomes = new Map();
  #closed = false;
  #unsubscribe;

  constructor(local, peers, known, { controlVm }) {
    if (!controlVm) throw new Error("Popcorn control VM is required for PeerBlobs.");
    this.local = local;
    this.peers = peers;
    this.known = known;
    this.controlVm = controlVm;
    this.#unsubscribe = controlVm.onEvent((payload) => {
      if (this.#closed || payload?.event !== "blob_request") return;
      const { peer_id: peerId, digest } = payload;
      const peer = [...this.peers()].find(
        (candidate) => candidate.remoteId === peerId && candidate.channel?.readyState === "open",
      );
      this.#otpStreams.set(digest, { peerId, stream: [], parts: undefined, completing: false });
      if (!peer) return;
      try {
        peer.channel.send(encode(wireMessage("blob_request", { digest })));
      } catch {
        // Channel may close between selection and send; disconnect/stall will rotate.
      }
    });
  }

  async get(digest, { startTimeoutMs = transferTimeout, signal } = {}) {
    signal?.throwIfAborted();
    const cached = await this.local.getBlob(digest);
    if (this.#closed) throw new Error("Peer transfers closed");
    signal?.throwIfAborted();
    if (cached) return cached;

    const peerIds = [...this.peers()]
      .filter(({ channel }) => channel?.readyState === "open")
      .map(({ remoteId }) => remoteId);
    await this.controlVm.cast(blobCoordinatorTarget, ["update_peers", peerIds]);

    const expired = new Error(`Waiting for peer blob ${digest.slice(0, 8)}`);
    const abortPromise = signal
      ? new Promise((_, reject) => {
          const onAbort = () => reject(signal.reason ?? new DOMException("Aborted", "AbortError"));
          signal.addEventListener("abort", onAbort, { once: true });
        })
      : null;
    const call = this.controlVm.call(
      blobCoordinatorTarget,
      ["fetch", digest, Math.max(1, Math.floor(startTimeoutMs))],
      { timeoutMs: transferTimeout + 5_000 },
    );
    const result = abortPromise ? await Promise.race([call, abortPromise]) : await call;
    if (this.#closed) throw new Error("Peer transfers closed");
    signal?.throwIfAborted();
    if (result !== "ok") throw expired;
    const outcome = this.#outcomes.get(digest);
    this.#outcomes.delete(digest);
    if (outcome?.error) throw outcome.error;
    const bytes = outcome?.bytes ?? await this.local.getBlob(digest);
    if (!bytes) throw expired;
    return bytes;
  }

  receive(peer, message) {
    if (message.type === "blob_request") {
      const { digest } = message;
      if (!this.known(digest)) return;
      const queue = this.#sending.get(peer.remoteId) ?? new Set();
      if (queue.has(digest) || queue.size >= 4) return;
      this.#sending.set(peer.remoteId, queue);
      queue.add(digest);
      void this.#send(peer.channel, digest)
        .catch((error) => console.warn("Peer blob send failed", error))
        .finally(() => queue.delete(digest));
      return;
    }

    const { digest, index, parts, data } = message;
    const active = this.#otpStreams.get(digest);
    if (!active || active.peerId !== peer.remoteId || active.completing) return;
    if (index !== active.stream.length) return;
    if (index && parts !== active.parts) return;
    const bytes = Uint8Array.fromBase64(data, { lastChunkHandling: "strict" });
    if (index < parts - 1 ? bytes.length !== blobPartBytes : !bytes.length || bytes.length > blobPartBytes) return;
    active.parts = parts;
    active.stream.push(bytes);
    void this.controlVm.cast(blobCoordinatorTarget, ["part_progress", digest, peer.remoteId]);
    if (active.stream.length !== parts) return;
    active.completing = true;
    const chunks = active.stream;
    active.stream = [];
    void this.#complete(digest, chunks);
  }

  async #complete(digest, parts) {
    const bytes = new Uint8Array((parts.length - 1) * blobPartBytes + parts.at(-1).length);
    for (const [index, part] of parts.entries()) bytes.set(part, index * blobPartBytes);
    const actual = await sha256(bytes);
    if (actual !== digest) {
      this.#otpStreams.delete(digest);
      if (!this.#closed) void this.controlVm.cast(blobCoordinatorTarget, ["hash_mismatch", digest]);
      return;
    }
    let outcome;
    try {
      if (this.known(digest)) await this.local.putBlob(bytes);
      outcome = { bytes };
    } catch (error) {
      outcome = { error };
    }
    if (this.#closed) return;
    this.#outcomes.set(digest, outcome);
    this.#otpStreams.delete(digest);
    void this.controlVm.cast(blobCoordinatorTarget, ["complete", digest]);
  }

  async #send(channel, digest) {
    const blob = await this.local.getBlob(digest);
    if (!blob) return;
    const bytes = new Uint8Array(blob);
    const parts = Math.ceil(bytes.length / blobPartBytes);
    if (parts > maxBlobParts) throw new Error("Self-play blob exceeds the peer transfer limit");
    for (let index = 0; index < parts; index++) {
      while (channel.readyState === "open" && channel.bufferedAmount > 256 * 1024) {
        await new Promise((resolve) => setTimeout(resolve, 20));
      }
      if (channel.readyState !== "open") return;
      const data = bytes.subarray(index * blobPartBytes, (index + 1) * blobPartBytes).toBase64();
      channel.send(encode(wireMessage("blob_part", { digest, index, parts, data })));
    }
  }

  updatePeers() {
    if (this.#closed) return;
    const peerIds = [...this.peers()]
      .filter(({ channel }) => channel?.readyState === "open")
      .map(({ remoteId }) => remoteId);
    void this.controlVm.cast(blobCoordinatorTarget, ["update_peers", peerIds]);
  }

  disconnect(peer) {
    this.#sending.delete(peer.remoteId);
    if (this.#closed) return;
    const peerIds = [...this.peers()]
      .filter((candidate) => candidate.remoteId !== peer.remoteId && candidate.channel?.readyState === "open")
      .map(({ remoteId }) => remoteId);
    void this.controlVm.cast(blobCoordinatorTarget, ["update_peers", peerIds]);
    void this.controlVm.cast(blobCoordinatorTarget, ["peer_disconnected", peer.remoteId]);
  }

  close() {
    this.#closed = true;
    this.#unsubscribe?.();
    this.#unsubscribe = undefined;
    this.#otpStreams.clear();
    this.#outcomes.clear();
    void this.controlVm.call(blobCoordinatorTarget, ["reset"]).catch(() => {});
  }
}
