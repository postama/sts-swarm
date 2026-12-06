import { delta, encode, inventory, validate, wireMessage } from "./protocol.mjs";
import { RtcRoom } from "./rtc_room.mjs";

export const defaultRoom = "main";

const presenceInterval = 2000;
const presenceTimeout = 7000;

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

export function roomSettings(signaling, room, ice, { hosted }) {
  const url = new URL(signaling);
  if (!["ws:", "wss:"].includes(url.protocol) || url.username || url.password) {
    throw new Error("Use a ws:// or wss:// signaling URL");
  }
  url.pathname = `/rooms/${room}`;
  url.search = "";
  url.hash = "";
  const iceServers = ice.trim() ? JSON.parse(ice) : [];
  if (!Array.isArray(iceServers)) throw new Error("ICE servers must be a JSON array");
  return { url, getIceServers: !ice.trim() && hosted ? hostedIceServers(url) : async () => iceServers };
}

function hostedIceServers(signaling) {
  const stun = [{ urls: "stun:stun.cloudflare.com:3478" }];
  if (signaling.protocol !== "wss:") return async () => stun;
  const url = new URL("/turn-credentials", signaling);
  url.protocol = "https:";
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
      const response = await fetch(url, { cache: "no-store", signal: AbortSignal.timeout(5000) });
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

  constructor({ url, getIceServers, hello, replica, apply, rates, onChange, onError, blobs }) {
    this.hello = wireMessage("hello", hello);
    this.replica = replica;
    this.apply = apply;
    this.rates = rates;
    this.onChange = onChange;
    this.blobs = blobs;
    this.rtc = new RtcRoom({
      url, getIceServers, peerId: hello.peer_id, onJoined: onChange, onError,
      onOpen: (peer) => {
        this.#peers.add(peer);
        peer.syncTimeout = setTimeout(() => peer.connection.close(), 15_000);
        this.#send(peer, this.hello);
      },
      onMessage: (peer, data) => this.enqueue(async () => {
        if (!this.#peers.has(peer)) return;
        try {
          const message = JSON.parse(data);
          if (message?.type === "hello" && message.engine_version !== this.hello.engine_version) {
            this.engineMismatch = true;
            this.rejected++;
            this.rtc.reject(peer);
            return;
          }
          await this.#receive(peer, validate(message));
        } catch (error) {
          this.#reject(error);
        }
      }).catch(onError),
      onClose: (peer) => {
        clearTimeout(peer.syncTimeout);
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

  enqueue(operation) {
    const response = this.#queue.then(operation);
    this.#queue = response.catch(() => {});
    return response.finally(this.onChange);
  }

  #send(peer, message) {
    if (peer.channel.readyState === "open") peer.channel.send(encode(message));
  }

  broadcast(message, source) {
    for (const peer of this.#peers) {
      if (peer !== source && peer.sentDelta) this.#send(peer, message);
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

  async #receive(peer, message) {
    if (message.type === "hello") {
      if (message.peer_id !== peer.remoteId || peer.hello) throw new Error("Unexpected hello");
      peer.hello = message;
      peer.pendingSync = [];
      this.#send(peer, inventory(this.replica));
    } else if (message.type === "sync") {
      if (!peer.hello || peer.sentDelta) throw new Error("Unexpected sync inventory");
      this.sync.requests++;
      for (const response of delta(this.replica, message)) {
        if (response.type === "manifest") this.sync.sentManifests++;
        if (response.type === "result") this.sync.sentResults++;
        this.#send(peer, response);
      }
      for (const state of this.replica.values()) {
        for (const claim of state.leases(Date.now())) this.#send(peer, claim);
      }
      this.#send(peer, wireMessage("sync_done", {}));
      this.#send(peer, this.#presence());
      peer.sentDelta = true;
    } else if (message.type === "sync_done") {
      if (!peer.pendingSync || !peer.sentDelta) throw new Error("Unexpected sync completion");
      const messages = peer.pendingSync;
      peer.pendingSync = null;
      this.#applyingSync = true;
      try {
        for (const item of messages) await this.#receiveLive(peer, item);
      } finally {
        this.#applyingSync = false;
      }
      if (!this.#peers.has(peer)) return;
      clearTimeout(peer.syncTimeout);
      peer.rates = Array(peer.hello.workers).fill(0);
      peer.lastSeen = Date.now();
      this.ready.set(peer.remoteId, peer);
    } else if (peer.pendingSync) {
      // A full replica can contain up to 1,024 results per manifest.
      if (peer.pendingSync.length >= 65_536) {
        peer.connection.close();
        throw new Error("Sync batch too large");
      }
      peer.pendingSync.push(message);
    } else {
      if (this.ready.get(peer.remoteId) !== peer) throw new Error("Expected sync inventory");
      await this.#receiveLive(peer, message);
    }
  }

  async #receiveLive(peer, message) {
    try {
      if (message.type === "blob_request" || message.type === "blob_part") {
        this.blobs?.receive(peer, message);
      } else if (message.type === "presence") {
        if (message.peer_id !== peer.remoteId || message.slot_sims_per_sec_milli.length !== peer.hello.workers) {
          throw new Error("Unexpected presence");
        }
        peer.rates = message.slot_sims_per_sec_milli;
        peer.lastSeen = Date.now();
      } else if (await this.apply(message)) {
        this.broadcast(message, peer);
      }
    } catch (error) {
      this.#reject(error);
    }
  }
}
