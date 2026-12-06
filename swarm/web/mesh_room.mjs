import { delta, encode, inventory, maxLeaseMs, validate, wireMessage } from "./protocol.mjs";
import { RtcRoom } from "./rtc_room.mjs";

export const defaultRoom = "main";

const presenceInterval = 2000;
const presenceTimeout = 7000;
const syncTimeout = 15_000;
const syncBufferLimit = 256 * 1024;
const maxSyncMessages = 65_536;

export function roomDefaults(location, signalingOverride = null) {
  const hostname = location.hostname.replace(/\.$/, "");
  const loopback = hostname === "localhost" || hostname.endsWith(".localhost") ||
    /^127(?:\.\d+){3}$/.test(hostname) || hostname === "[::1]";
  const hosted = location.protocol === "https:" && !loopback;
  const originSignaling = location.origin.replace(/^http/, "ws");
  return {
    hosted,
    signaling: signalingOverride ?? originSignaling,
    originSignaling,
  };
}

function roomPinKey(origin, room) {
  return `spire-admin-pin:${origin}/${room}`;
}

export function savedRoomPin(origin, room) {
  return localStorage.getItem(roomPinKey(origin, room));
}

export function rememberRoomPin(origin, authority) {
  localStorage.setItem(roomPinKey(origin, authority.room), authority.publicHex);
}

export function roomSettings(signaling, room, ice, { hosted, originSignaling }, getInvite) {
  const url = new URL(signaling);
  if (!["ws:", "wss:"].includes(url.protocol) || url.username || url.password) {
    throw new Error("Use a ws:// or wss:// signaling URL");
  }
  url.pathname = `/rooms/${room}`;
  url.search = "";
  url.hash = "";
  const iceServers = ice.trim() ? JSON.parse(ice) : [];
  if (!Array.isArray(iceServers)) throw new Error("ICE servers must be a JSON array");
  return {
    url, getInvite,
    getIceServers: !ice.trim() && hosted ? hostedIceServers(url, originSignaling, getInvite) : async () => iceServers,
  };
}

function hostedIceServers(signaling, originSignaling = signaling.origin, getInvite) {
  const stun = [{ urls: "stun:stun.cloudflare.com:3478" }];
  if (signaling.protocol !== "wss:") return async () => stun;
  let cached;
  let pending;
  let retryAt = 0;
  return async () => {
    const now = performance.now();
    if (cached && now < cached.expiresAt - cached.ttl / 2) return cached.iceServers;
    if (now < retryAt) return stun;
    return pending ??= refresh(now).finally(() => { pending = undefined; });
  };

  async function refresh(now) {
    try {
      const url = new URL("/turn-credentials", signaling);
      url.protocol = "https:";
      const invite = await getInvite?.();
      if (invite) url.searchParams.set("invite", invite);
      const response = await fetch(url, { cache: "no-store", signal: AbortSignal.timeout(5000) });
      if (response.status === 403 && signaling.origin === originSignaling) return null;
      if (response.ok) {
        const { iceServers, ttl } = await response.json();
        if (Number.isSafeInteger(ttl) && ttl > 0 && Array.isArray(iceServers) &&
            iceServers.length && iceServers.every(validIceServer)) {
          cached = { iceServers, ttl: ttl * 1000, expiresAt: now + ttl * 1000 };
          return iceServers;
        }
      }
    } catch {
      // An unreachable TURN endpoint still permits direct ICE and STUN.
    }
    retryAt = performance.now() + 5000;
    return stun;
  }
}

function validIceServer(server) {
  const urls = [server?.urls].flat();
  return urls.length && urls.every((url) => typeof url === "string" && /^(stun|stuns|turn|turns):/.test(url)) &&
    (!urls.some((url) => /^turns?:/.test(url)) ||
      (typeof server.username === "string" && typeof server.credential === "string"));
}

export class MeshRoom {
  #peers = new Set();
  #queue = Promise.resolve();
  #applyingSync = false;
  #timer;
  ready = new Map();
  rejected = 0;
  engineMismatch = false;
  sync = { requests: 0, sentManifests: 0, sentResults: 0 };

  constructor({ url, getInvite, getIceServers, hello, replica, apply, persistSync, rates, onChange, onError, onLocked, onPeerReady, blobs }) {
    this.hello = wireMessage("hello", hello);
    this.replica = replica;
    this.apply = apply;
    this.persistSync = persistSync;
    this.rates = rates;
    this.onChange = onChange;
    this.onPeerReady = onPeerReady;
    this.blobs = blobs;
    this.rtc = new RtcRoom({
      url, getInvite, getIceServers, peerId: hello.peer_id, onJoined: onChange, onError, onLocked,
      onOpen: (peer) => {
        this.#peers.add(peer);
        peer.syncAbort = new AbortController();
        this.#expectSync(peer);
        this.#send(peer, this.hello);
      },
      onMessage: (peer, data) => {
        if (!this.#peers.has(peer)) return;
        let message;
        try {
          message = JSON.parse(data);
          if (message?.type === "hello" && message.engine_version !== this.hello.engine_version) {
            this.engineMismatch = true;
            this.rejected++;
            this.rtc.reject(peer);
            return;
          }
          validate(message);
        } catch (error) {
          this.#reject(error);
          return;
        }
        if (message.type === "sync_done") {
          peer.receivedSyncDone = true;
          clearTimeout(peer.syncTimeout);
        } else if (!peer.receivedSyncDone) {
          this.#expectSync(peer);
        }
        const receivedAt = message.type === "claim" ? Date.now() : undefined;
        const blobMessage = message.type === "blob_request" || message.type === "blob_part";
        return this.enqueue(async () => {
          if (!this.#peers.has(peer)) return;
          try {
            await this.#receive(peer, message, receivedAt);
          } catch (error) {
            this.#reject(error);
          }
        }, { notify: !blobMessage }).catch(onError);
      },
      onClose: (peer) => {
        clearTimeout(peer.syncTimeout);
        peer.syncAbort?.abort();
        this.#peers.delete(peer);
        if (this.ready.get(peer.remoteId) === peer) this.ready.delete(peer.remoteId);
        this.blobs?.disconnect(peer);
        onChange();
      },
    });
    this.#timer = setInterval(() => {
      this.publishPresence();
      onChange();
    }, presenceInterval);
    addEventListener("pagehide", this.#onPageHide);
  }

  #onPageHide = (event) => {
    if (!event.persisted) clearInterval(this.#timer);
  };

  close() {
    clearInterval(this.#timer);
    removeEventListener("pagehide", this.#onPageHide);
    this.rtc.close();
  }

  get joined() {
    return this.rtc.joined ?? false;
  }

  get applyingSync() {
    return this.#applyingSync;
  }

  blobPeers() {
    return [...this.ready.values()].filter((peer) => peer.sentDelta);
  }

  enqueue(operation, { notify = true } = {}) {
    const response = this.#queue.then(operation);
    this.#queue = response.catch(() => {});
    return notify ? response.finally(this.onChange) : response;
  }

  #send(peer, message) {
    if (peer.channel.readyState === "open") peer.channel.send(encode(message));
  }

  broadcast(message, source) {
    for (const peer of this.#peers) {
      if (peer === source) continue;
      if (peer.sentDelta) this.#send(peer, message);
      else if (peer.outgoingSync) {
        if (peer.outgoingSync.length >= maxSyncMessages) this.rtc.disconnect(peer);
        else peer.outgoingSync.push({ message, expiresAt: message.type === "claim" ? Date.now() + message.ttl_ms : undefined });
      }
    }
  }

  #presence() {
    return wireMessage("presence", {
      peer_id: this.hello.peer_id, slot_sims_per_sec_milli: this.rates(),
    });
  }

  publishPresence() {
    this.broadcast(this.#presence());
  }

  computePeers(now = Date.now()) {
    return [...this.ready.values()].filter((peer) =>
      peer.hello.workers > 0 && now - peer.lastSeen <= presenceTimeout).map((peer) => ({
      peerId: peer.remoteId, runtime: peer.hello.runtime, engineVersion: peer.hello.engine_version,
      workers: peer.hello.workers, slotSimsPerSec: peer.rates.map((rate) => rate / 1000),
    }));
  }

  #reject(error) {
    this.rejected++;
    console.warn("Rejected swarm message", String(error));
  }

  #expectSync(peer) {
    clearTimeout(peer.syncTimeout);
    peer.syncTimeout = setTimeout(() => this.rtc.disconnect(peer), syncTimeout);
  }

  async #sendSync(peer, inventory) {
    const { channel } = peer;
    channel.bufferedAmountLowThreshold = syncBufferLimit;
    const send = async (message, expiresAt) => {
      if (channel.bufferedAmount > syncBufferLimit) {
        const signal = AbortSignal.any([peer.syncAbort.signal, AbortSignal.timeout(syncTimeout)]);
        signal.throwIfAborted();
        await new Promise((resolve, reject) => {
          const drained = () => {
            signal.removeEventListener("abort", aborted);
            resolve();
          };
          const aborted = () => {
            channel.removeEventListener("bufferedamountlow", drained);
            reject(signal.reason);
          };
          channel.addEventListener("bufferedamountlow", drained, { once: true });
          signal.addEventListener("abort", aborted, { once: true });
        });
      }
      peer.syncAbort.signal.throwIfAborted();
      if (expiresAt === undefined) this.#send(peer, message);
      else {
        const ttl_ms = Math.min(maxLeaseMs, expiresAt - Date.now());
        if (ttl_ms > 0) this.#send(peer, { ...message, ttl_ms });
      }
    };

    for (const message of delta(this.replica, inventory)) {
      await send(message);
      if (message.type === "manifest") this.sync.sentManifests++;
      if (message.type === "result") this.sync.sentResults++;
    }
    for (const state of this.replica.values()) {
      for (const { expires_at, ...claim } of state.leases(Date.now())) await send(claim, expires_at);
    }
    await send(wireMessage("sync_done", {}));
    await send(this.#presence());
    for (const { message, expiresAt } of peer.outgoingSync) await send(message, expiresAt);
    peer.outgoingSync = null;
    peer.sentDelta = true;
  }

  async #receive(peer, message, receivedAt) {
    if (message.type === "hello") {
      if (message.peer_id !== peer.remoteId || peer.hello) throw new Error("Unexpected hello");
      peer.hello = message;
      peer.pendingSync = [];
      this.#send(peer, inventory(this.replica));
    } else if (message.type === "sync") {
      if (!peer.hello || peer.outgoingSync || peer.sentDelta) throw new Error("Unexpected sync inventory");
      this.sync.requests++;
      peer.outgoingSync = [];
      void this.#sendSync(peer, message).catch((error) => {
        if (!this.#peers.has(peer)) return;
        this.#reject(error);
        this.rtc.disconnect(peer);
      });
    } else if (message.type === "sync_done") {
      if (!peer.pendingSync || (!peer.outgoingSync && !peer.sentDelta)) {
        this.rtc.disconnect(peer);
        throw new Error("Unexpected sync completion");
      }
      const messages = peer.pendingSync;
      peer.pendingSync = null;
      const cache = { messages: [], manifests: new Set() };
      this.#applyingSync = true;
      try {
        for (const item of messages) await this.#receiveLive(peer, item.message, cache, item.receivedAt);
        await this.persistSync(cache.messages);
      } finally {
        this.#applyingSync = false;
      }
      if (!this.#peers.has(peer)) return;
      peer.rates = Array(peer.hello.workers).fill(0);
      peer.lastSeen = Date.now();
      this.ready.set(peer.remoteId, peer);
      this.onPeerReady?.();
    } else if (peer.pendingSync) {
      // A full replica can contain up to 1,024 results per manifest.
      if (peer.pendingSync.length >= maxSyncMessages) {
        this.rtc.disconnect(peer);
        throw new Error("Sync batch too large");
      }
      peer.pendingSync.push({ message, receivedAt });
    } else {
      if (this.ready.get(peer.remoteId) !== peer) throw new Error("Expected sync inventory");
      await this.#receiveLive(peer, message, undefined, receivedAt);
    }
  }

  async #receiveLive(peer, message, cache, receivedAt) {
    try {
      if (message.type === "blob_request" || message.type === "blob_part") {
        this.blobs?.receive(peer, message);
      } else if (message.type === "presence") {
        if (message.peer_id !== peer.remoteId || message.slot_sims_per_sec_milli.length !== peer.hello.workers) {
          throw new Error("Unexpected presence");
        }
        peer.rates = message.slot_sims_per_sec_milli;
        peer.lastSeen = Date.now();
      } else {
        const applied = await this.apply(message, cache, receivedAt);
        // Relaying a relative TTL around the mesh can continually renew a lease.
        if (applied && message.type !== "claim") this.broadcast(message, peer);
      }
    } catch (error) {
      this.#reject(error);
    }
  }
}
