import { sha256 } from "./blobs.mjs";
import { blobPartBytes, maxBlobParts, protocolVersion } from "./protocol.mjs";

const transferTimeout = 60_000;
const blobCoordinatorTarget = "spire_swarm_blob_coordinator";

export class PeerBlobs {
  #sending = new Map();
  #transfers = new Map();
  #transient = new Map();
  #shutdown = new AbortController();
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
      const transfer = this.#transfers.get(digest);
      if (!transfer || transfer.outcome) return;
      const previous = transfer.attempt;
      const peer = [...this.peers()].find(
        (candidate) => candidate.remoteId === peerId && candidate.channel?.readyState === "open",
      );
      const attempt = { peerId, number: (previous?.number ?? 0) + 1, stream: [], reportedAt: 0 };
      transfer.attempt = attempt;
      let sent = false;
      try {
        if (peer) {
          peer.channel.send(JSON.stringify({ type: "blob_request", protocol_version: protocolVersion, digest }));
          sent = true;
        }
      } catch {
        // OTP handles disconnects and retries.
      }
      this.#publish(transfer, { stage: sent ? "requesting" : "waiting", attempt: attempt.number });
    });
  }

  #publish(transfer, status) {
    transfer.status = status;
    for (const caller of transfer.callers) caller.onProgress?.(status);
  }

  activity() {
    const counts = {};
    for (const { callers } of this.#transfers.values()) {
      for (const kind of new Set([...callers].map((caller) => caller.kind))) {
        counts[kind] = (counts[kind] ?? 0) + 1;
      }
    }
    return counts;
  }

  openTransient(id) {
    const controller = new AbortController();
    const entry = { controller };
    this.#transient.set(id, entry);

    return {
      signal: controller.signal,
      offer: (digest, bytes) => Object.assign(entry, { digest, bytes }),
      close: () => this.closeTransient(id),
    };
  }

  closeTransient(id) {
    this.#transient.get(id)?.controller.abort(new Error("Gradient batch expired"));
    this.#transient.delete(id);
  }

  async get(digest, { startTimeoutMs = transferTimeout, signal, kind = "background", onProgress } = {}) {
    const activeSignal = signal ? AbortSignal.any([signal, this.#shutdown.signal]) : this.#shutdown.signal;
    activeSignal.throwIfAborted();
    onProgress?.({ stage: "checking" });
    const cached = await this.local.getBlob(digest);
    activeSignal.throwIfAborted();
    if (cached) return cached;

    const peerIds = [...this.peers()]
      .filter(({ channel }) => channel?.readyState === "open")
      .map(({ remoteId }) => remoteId);
    await this.controlVm.cast(blobCoordinatorTarget, ["update_peers", peerIds]);
    activeSignal.throwIfAborted();

    let transfer = this.#transfers.get(digest);
    if (!transfer || transfer.outcome) {
      transfer = { callers: new Set(), pending: 0, status: { stage: "waiting" } };
      this.#transfers.set(digest, transfer);
    }
    const caller = { kind, onProgress };
    transfer.callers.add(caller);
    transfer.pending++;
    onProgress?.(transfer.status);

    const aborted = Promise.withResolvers();
    const onAbort = () => {
      transfer.callers.delete(caller);
      aborted.reject(activeSignal.reason);
    };
    activeSignal.addEventListener("abort", onAbort, { once: true });
    // Each fetch keeps its own OTP deadline. Keep the shared stream and outcome
    // until every OTP call settles, including calls whose UI has closed.
    const call = this.controlVm.call(
      blobCoordinatorTarget,
      ["fetch", digest, Math.max(1, Math.floor(startTimeoutMs))],
      { timeoutMs: transferTimeout + 5_000 },
    ).finally(() => {
      if (--transfer.pending === 0 && this.#transfers.get(digest) === transfer) {
        this.#transfers.delete(digest);
      }
    });

    try {
      const result = await Promise.race([call, aborted.promise]);
      activeSignal.throwIfAborted();
      if (result !== "ok") {
        const connected = [...this.peers()].some(({ channel }) => channel?.readyState === "open");
        const message = transfer.integrityFailed ? "Peer recording integrity verification failed."
          : transfer.received ? "Peer recording transfer timed out."
          : connected ? "No peer started the recording transfer."
          : "No peers are connected to retrieve this recording.";
        throw new Error(message);
      }
      if (transfer.outcome?.error) throw transfer.outcome.error;
      const bytes = transfer.outcome?.bytes ?? await this.local.getBlob(digest);
      activeSignal.throwIfAborted();
      if (!bytes) throw new Error("Peer recording transfer completed without readable data.");
      return bytes;
    } finally {
      activeSignal.removeEventListener("abort", onAbort);
      transfer.callers.delete(caller);
    }
  }

  receive(peer, message) {
    if (this.#closed) return;
    // Blob frames bypass the OTP metadata decoder on the data channel.
    try {
      if (!validBlobFrame(message)) return;
    } catch {
      return;
    }
    if (message.type !== "blob_request" && message.type !== "blob_part") return;
    if (message.type === "blob_request") {
      const { digest } = message;
      const transient = [...this.#transient.values()].find((entry) => entry.digest === digest);
      if (!transient && !this.known(digest)) return;
      const queue = this.#sending.get(peer.remoteId) ?? new Set();
      if (queue.has(digest) || queue.size >= 4) return;
      this.#sending.set(peer.remoteId, queue);
      queue.add(digest);
      void this.#send(peer.channel, digest, transient?.bytes)
        .catch((error) => console.warn("Peer blob send failed", error))
        .finally(() => queue.delete(digest));
      return;
    }

    const { digest, index, parts, data } = message;
    const transfer = this.#transfers.get(digest);
    const active = transfer?.attempt;
    if (!active || active.peerId !== peer.remoteId || active.completing) return;
    if (index !== active.stream.length) return;
    if (index && parts !== active.parts) return;
    let bytes;
    try {
      bytes = Uint8Array.fromBase64(data, { lastChunkHandling: "strict" });
    } catch (error) {
      if (error instanceof SyntaxError) return;
      throw error;
    }
    if (index < parts - 1 ? bytes.length !== blobPartBytes : !bytes.length || bytes.length > blobPartBytes) return;
    active.parts = parts;
    active.stream.push(bytes);
    transfer.received = true;
    void this.controlVm.cast(blobCoordinatorTarget, ["part_progress", digest, peer.remoteId]);
    const received = active.stream.length;
    const now = performance.now();
    if (received === 1 || received === parts || now - active.reportedAt >= 100) {
      active.reportedAt = now;
      this.#publish(transfer, { stage: "receiving", attempt: active.number, received, parts });
    }
    if (received !== parts) return;
    active.completing = true;
    const chunks = active.stream;
    active.stream = [];
    void this.#complete(digest, transfer, active, chunks);
  }

  async #complete(digest, transfer, attempt, parts) {
    const current = () => !this.#closed && this.#transfers.get(digest) === transfer && transfer.attempt === attempt;
    const bytes = new Uint8Array((parts.length - 1) * blobPartBytes + parts.at(-1).length);
    for (const [index, part] of parts.entries()) bytes.set(part, index * blobPartBytes);
    this.#publish(transfer, { stage: "verifying", attempt: attempt.number });
    const actual = await sha256(bytes);
    if (!current()) return;
    if (actual !== digest) {
      transfer.integrityFailed = true;
      this.#publish(transfer, { stage: "waiting", attempt: attempt.number });
      void this.controlVm.cast(blobCoordinatorTarget, ["hash_mismatch", digest]);
      return;
    }
    try {
      if (this.known(digest)) {
        this.#publish(transfer, { stage: "saving", attempt: attempt.number });
        await this.local.putBlob(bytes);
      }
      if (current()) transfer.outcome = { bytes };
    } catch (error) {
      if (current()) transfer.outcome = { error };
    }
    if (current()) void this.controlVm.cast(blobCoordinatorTarget, ["complete", digest]);
  }

  async #send(channel, digest, transient) {
    const blob = transient ?? await this.local.getBlob(digest);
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
      channel.send(JSON.stringify({ type: "blob_part", protocol_version: protocolVersion, digest, index, parts, data }));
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
    for (const transfer of this.#transfers.values()) {
      const attempt = transfer.attempt;
      if (attempt?.peerId === peer.remoteId) {
        this.#publish(transfer, { stage: "interrupted", attempt: attempt.number });
      }
    }
    void this.controlVm.cast(blobCoordinatorTarget, ["peer_disconnected", peer.remoteId]);
  }

  close() {
    this.#closed = true;
    this.#unsubscribe?.();
    this.#unsubscribe = undefined;
    this.#shutdown.abort(new Error("Peer transfers closed"));
    for (const id of this.#transient.keys()) this.closeTransient(id);
    this.#transfers.clear();
    void this.controlVm.call(blobCoordinatorTarget, ["reset"]).catch(() => {});
  }
}

function validBlobFrame(message) {
  if (!message || typeof message !== "object" || Array.isArray(message) || message.protocol_version !== protocolVersion) return false;
  const keys = Object.keys(message).sort();
  if (message.type === "blob_request") {
    return keys.join(",") === "digest,protocol_version,type" && /^[0-9a-f]{64}$/.test(message.digest);
  }
  if (message.type !== "blob_part" || keys.join(",") !== "data,digest,index,parts,protocol_version,type") return false;
  return /^[0-9a-f]{64}$/.test(message.digest) && Number.isInteger(message.parts) && message.parts > 0 && message.parts <= maxBlobParts && Number.isInteger(message.index) && message.index >= 0 && message.index < message.parts && typeof message.data === "string" && message.data.length > 0 && message.data.length <= blobPartBytes * 4 / 3;
}
