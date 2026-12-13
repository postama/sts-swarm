import { sha256 } from "./blobs.mjs";
import { blobPartBytes, encode, maxBlobParts, wireMessage } from "./protocol.mjs";

const transferTimeout = 60_000;
const stallTimeout = 2000;

export class PeerBlobs {
  #pending = new Map();
  #sending = new Map();
  #closed = false;

  constructor(local, peers, known) {
    this.local = local;
    this.peers = peers;
    this.known = known;
  }

  async get(digest, { startTimeoutMs = transferTimeout, signal } = {}) {
    signal?.throwIfAborted();
    const cached = await this.local.getBlob(digest);
    if (this.#closed) throw new Error("Peer transfers closed");
    signal?.throwIfAborted();
    if (cached) return cached;
    const request = this.#pending.get(digest) ?? this.#request(digest);
    const expired = new Error(`Waiting for peer blob ${digest.slice(0, 8)}`);
    const deadline = Promise.withResolvers();
    const expire = () => deadline.reject(expired);
    const onAbort = () => deadline.reject(signal.reason ?? new DOMException("Aborted", "AbortError"));
    let timer = setTimeout(expire, request.started ? transferTimeout : startTimeoutMs);
    const started = () => {
      clearTimeout(timer);
      timer = setTimeout(expire, transferTimeout);
    };
    if (!request.started && startTimeoutMs < transferTimeout) request.onStart.add(started);
    signal?.addEventListener("abort", onAbort, { once: true });
    request.waiting++;
    try {
      return await Promise.race([request.promise, deadline.promise]);
    } finally {
      clearTimeout(timer);
      signal?.removeEventListener("abort", onAbort);
      request.onStart.delete(started);
      request.waiting--;
      if (!request.waiting && this.#pending.get(digest) === request) {
        clearTimeout(request.retry);
        request.reject(signal?.aborted ? (signal.reason ?? expired) : expired);
      }
    }
  }

  #request(digest) {
    const request = { ...Promise.withResolvers(), tried: new Set(), waiting: 0, onStart: new Set() };
    request.promise = request.promise.finally(() => {
      clearTimeout(request.retry);
      this.#pending.delete(digest);
    });
    this.#pending.set(digest, request);
    this.#rotate(request, digest);
    return request;
  }

  #waitForPart(request, digest) {
    clearTimeout(request.retry);
    request.retry = setTimeout(() => this.#rotate(request, digest), stallTimeout);
  }

  #rotate(request, digest) {
    const peers = [...this.peers()].filter(({ channel }) => channel.readyState === "open");
    let peer = peers.find((candidate) => !request.tried.has(candidate));
    if (!peer) {
      request.tried.clear();
      [peer] = peers;
    }
    request.peer = peer;
    request.stream = [];
    this.#waitForPart(request, digest);
    if (!peer) return;
    request.tried.add(peer);
    try {
      peer.channel.send(encode(wireMessage("blob_request", { digest })));
    } catch (error) {
      // The channel may close or fill between selection and send.
      if (error.name !== "InvalidStateError" && error.name !== "OperationError") request.reject(error);
    }
  }

  receive(peer, message) {
    if (message.type === "blob_request") {
      const { digest } = message;
      if (!this.known(digest)) return;
      const queue = this.#sending.get(peer) ?? new Set();
      if (queue.has(digest) || queue.size >= 4) return;
      this.#sending.set(peer, queue);
      queue.add(digest);
      void this.#send(peer.channel, digest).catch((error) => console.warn("Peer blob send failed", error))
        .finally(() => queue.delete(digest));
      return;
    }

    const { digest, index, parts, data } = message;
    const request = this.#pending.get(digest);
    if (!request || request.peer !== peer || request.completing) return;
    const stream = request.stream;
    // The selected peer sends one sequential stream over its ordered channel.
    if (index !== stream.length) return;
    if (index && parts !== stream.parts) return;
    const bytes = Uint8Array.fromBase64(data, { lastChunkHandling: "strict" });
    if (index < parts - 1 ? bytes.length !== blobPartBytes : !bytes.length || bytes.length > blobPartBytes) return;
    if (!request.started) {
      request.started = true;
      for (const started of request.onStart) started();
      request.onStart.clear();
    }
    stream.parts = parts;
    stream.push(bytes);
    if (stream.length !== parts) {
      this.#waitForPart(request, digest);
      return;
    }
    clearTimeout(request.retry);
    request.completing = true;
    request.stream = [];
    void this.#complete(request, digest, stream).catch((error) => request.reject(error));
  }

  async #complete(request, digest, parts) {
    const bytes = new Uint8Array((parts.length - 1) * blobPartBytes + parts.at(-1).length);
    for (const [index, part] of parts.entries()) bytes.set(part, index * blobPartBytes);
    const actual = await sha256(bytes);
    if (this.#pending.get(digest) !== request) return;
    if (actual !== digest) {
      request.completing = false;
      this.#waitForPart(request, digest);
      return;
    }
    if (this.known(digest)) await this.local.putBlob(bytes);
    request.resolve(bytes);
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

  disconnect(peer) {
    this.#sending.delete(peer);
    if (this.#closed) return;
    for (const [digest, request] of this.#pending) {
      request.tried.delete(peer);
      if (request.peer === peer && !request.completing) this.#rotate(request, digest);
    }
  }

  close() {
    this.#closed = true;
    for (const request of this.#pending.values()) request.reject(new Error("Peer transfers closed"));
    this.#pending.clear();
  }
}
