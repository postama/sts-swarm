export class OtpMesh {
  #queue = Promise.resolve();
  #applyingSync = false;
  #pendingSyncEvents = 0;
  #receivedSyncBatches = 0;
  #lastSyncBatchAt = null;
  #syncCaches = new Map();
  #unsubscribe;
  #presenceTimer;
  #closed = false;
  #meshId = crypto.randomUUID();
  #computePeers = [];
  #updatingPeers = {};
  ready = new Map();
  joined = false;
  rejected = 0;
  engineMismatch = false;
  sync = { requests: 0, sentManifests: 0, sentResults: 0 };

  constructor({
    controlVm, url, getInvite, getIceServers, hello, apply, persistSync, rates,
    onChange, onError, onLocked, onPeerReady, onEngineUpdate, onEngineMismatch, onReconnected, blobs,
  }) {
    this.controlVm = controlVm;
    this.apply = apply;
    this.persistSync = persistSync;
    this.rates = rates;
    this.onChange = onChange;
    this.onError = onError;
    this.onLocked = onLocked;
    this.onPeerReady = onPeerReady;
    this.blobs = blobs;
    this.rtc = {
      socket: { readyState: WebSocket.CONNECTING },
      paths: async () => [],
      connections: () => [...(globalThis.__spireOtpPeers?.values() ?? [])].map(({ remoteId, connection, channel }) => ({
        peer: remoteId,
        ice: connection?.iceConnectionState,
        rtc: connection?.connectionState,
        channel: channel?.readyState,
        signaling: connection?.signalingState,
      })),
    };

    globalThis.__spireOtpBlobHandler = (peer, message) => {
      if (!this.#closed) this.blobs?.receive(peer, message);
    };
    globalThis.__spireOtpGetIceServers = getIceServers;

    const applyMeshState = (s) => {
      if (this.#closed) return;
      this.joined = Boolean(s.joined);
      this.rtc.socket = { readyState: this.joined ? WebSocket.OPEN : WebSocket.CONNECTING };
      this.rejected = s.rejected ?? 0;
      this.engineMismatch = Boolean(s.engineMismatch);
      this.sync = s.sync ?? this.sync;
      this.#computePeers = s.computePeers ?? [];
      this.#updatingPeers = s.updatingPeers ?? {};
      const nextReady = new Map();
      for (const id of s.ready ?? []) {
        const entry = globalThis.__spireOtpPeers?.get(id);
        nextReady.set(id, { remoteId: id, channel: entry?.channel, sentDelta: true });
      }
      this.ready = nextReady;
      this.blobs?.updatePeers?.();
      this.onChange?.();
    };

    this.#unsubscribe = controlVm.onEvent((payload) => {
      if (this.#closed || !payload || typeof payload !== "object") return;
      if (payload.event === "mesh_state") {
        if (this.#pendingSyncEvents > 0) {
          void this.enqueue(() => applyMeshState(payload.state), { notify: false });
        } else {
          applyMeshState(payload.state);
        }
      } else if (payload.event === "mesh_sync_chunk") {
        const remoteId = payload.remote_id;
        const messages = payload.messages ?? [];
        this.#pendingSyncEvents++;
        void this.enqueue(async () => {
          try {
            let cache = this.#syncCaches.get(remoteId);
            if (!cache) {
              cache = { messages: [], manifests: new Set() };
              this.#syncCaches.set(remoteId, cache);
            }
            this.#applyingSync = true;
            this.onChange?.();
            for (const msg of messages) {
              await this.apply(msg, cache, Date.now());
            }
          } finally {
            this.#pendingSyncEvents--;
          }
        }).catch((err) => this.onError?.(err));
      } else if (payload.event === "mesh_sync_batch") {
        const remoteId = payload.remote_id;
        const messages = payload.messages ?? [];
        this.#pendingSyncEvents++;
        void this.enqueue(async () => {
          const cache = this.#syncCaches.get(remoteId) ?? { messages: [], manifests: new Set() };
          this.#syncCaches.set(remoteId, cache);
          this.#applyingSync = true;
          this.onChange?.();
          try {
            for (const msg of messages) {
              await this.apply(msg, cache, Date.now());
            }
            await this.persistSync(cache.messages);
            this.#receivedSyncBatches++;
            this.#lastSyncBatchAt = Date.now();
          } finally {
            this.#pendingSyncEvents--;
            this.#syncCaches.delete(remoteId);
            this.#applyingSync = this.#syncCaches.size > 0;
          }
        }).catch((err) => this.onError?.(err));
      } else if (payload.event === "mesh_applied") {
        const msg = payload.message;
        void this.enqueue(async () => {
          await this.apply(msg, undefined, Date.now());
        }).catch((err) => this.onError?.(err));
      } else if (payload.event === "mesh_peer_ready") {
        this.onPeerReady?.();
      } else if (payload.event === "mesh_peer_closed") {
        const remoteId = payload.remote_id;
        void this.enqueue(async () => {
          const cache = this.#syncCaches.get(remoteId);
          if (!cache) return;
          this.#syncCaches.delete(remoteId);
          try {
            if (cache.messages.length) await this.persistSync(cache.messages);
          } finally {
            this.#applyingSync = this.#syncCaches.size > 0;
          }
        }).catch((err) => this.onError?.(err));
        this.blobs?.disconnect({ remoteId });
      } else if (payload.event === "mesh_locked") {
        this.onLocked?.();
      } else if (payload.event === "mesh_engine_update") {
        onEngineUpdate?.({
          engineVersion: payload.engine_version, from: payload.from, updating: payload.updating,
        });
      } else if (payload.event === "mesh_engine_mismatch") {
        onEngineMismatch?.(payload.remote_id);
      } else if (payload.event === "mesh_reconnected") {
        onReconnected?.();
      }
    });

    void this.#boot(url, getInvite, getIceServers, hello);
    this.#presenceTimer = setInterval(() => this.publishPresence(), 2000);
  }

  async #boot(url, getInvite, getIceServers, hello) {
    try {
      const address = new URL(url);
      const invite = getInvite && await getInvite();
      if (invite) address.searchParams.set("invite", invite);
      const iceServers = getIceServers ? await getIceServers() : [];
      if (this.#closed) return;
      if (iceServers === null) {
        this.onLocked?.();
        return;
      }
      await this.controlVm.controlCall(["mesh_open", {
        mesh_id: this.#meshId,
        peer_id: hello.peer_id,
        url: address.href,
        hello,
        ice_servers: iceServers,
      }], { timeoutMs: 15_000 });
    } catch (error) {
      if (!this.#closed) this.onError?.(error);
    }
  }

  get applyingSync() {
    return this.#applyingSync;
  }

  get receivedSyncBatches() {
    return this.#receivedSyncBatches;
  }

  get lastSyncBatchAt() {
    return this.#lastSyncBatchAt;
  }

  enqueue(operation, { notify = true } = {}) {
    const response = this.#queue.then(operation);
    this.#queue = response.catch(() => {});
    return notify ? response.finally(this.onChange) : response;
  }

  broadcast(message) {
    if (this.#closed) return;
    void this.controlVm.controlCast(["mesh_broadcast", message]);
  }

  publishPresence() {
    if (this.#closed) return;
    void this.controlVm.controlCast(["mesh_publish_presence", this.rates()]);
  }

  computePeers() {
    return [...this.#computePeers];
  }

  updatingPeers() {
    return { ...this.#updatingPeers };
  }

  announceEngineUpdate(engineVersion, updating = true) {
    if (!this.#closed) {
      void this.controlVm.controlCast(["mesh_announce_engine_update", engineVersion, Boolean(updating)]);
    }
  }

  async flush() {
    if (this.#closed) return;
    try {
      await this.controlVm.controlCall(["mesh_flush"], { timeoutMs: 5000 });
    } catch (error) {
      if (!this.#closed) throw error;
    }
  }

  blobPeers() {
    const peers = [];
    for (const id of this.ready.keys()) {
      const entry = globalThis.__spireOtpPeers?.get(id);
      if (entry?.channel?.readyState === "open") {
        peers.push({ remoteId: id, channel: entry.channel });
      }
    }
    return peers;
  }

  disconnectPeer(remoteId) {
    const entry = globalThis.__spireOtpPeers?.get(remoteId);
    try { entry?.channel?.close(); } catch {}
    try { entry?.connection?.close(); } catch {}
  }

  close() {
    if (this.#closed) return;
    this.#closed = true;
    clearInterval(this.#presenceTimer);
    this.#unsubscribe?.();
    this.#unsubscribe = undefined;
    void this.controlVm.controlCall(["mesh_close", this.#meshId]).catch(() => {});
  }
}
