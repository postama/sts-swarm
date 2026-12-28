export class OtpMesh {
  #queue = Promise.resolve();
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
    controlVm, url, getInvite, getIceServers, hello, persistSync, rates,
    onChange, onError, onLocked, onPeerReady, onEngineUpdate, onEngineMismatch, onReconnected, blobs,
  }) {
    this.controlVm = controlVm;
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
      } else if (payload.event === "mesh_sync_batch") {
        this.#finishSync(payload.remote_id, true);
      } else if (payload.event === "mesh_peer_ready") {
        void this.enqueue(() => this.onPeerReady?.(), { notify: false });
      } else if (payload.event === "mesh_peer_closed") {
        this.#finishSync(payload.remote_id, false);
        this.blobs?.disconnect({ remoteId: payload.remote_id });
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

  cacheSync(remoteId, messages) {
    const cache = this.#syncCaches.get(remoteId) ?? [];
    for (const message of messages) cache.push(message);
    this.#syncCaches.set(remoteId, cache);
  }

  #finishSync(remoteId, complete) {
    const messages = this.#syncCaches.get(remoteId);
    this.#syncCaches.delete(remoteId);
    if (!complete && !messages) return;
    this.#pendingSyncEvents++;
    void this.enqueue(async () => {
      try {
        if (complete || messages?.length) await this.persistSync?.(messages ?? []);
        if (complete) {
          this.#receivedSyncBatches++;
          this.#lastSyncBatchAt = Date.now();
        }
      } finally {
        this.#pendingSyncEvents--;
      }
    }).catch((err) => this.onError?.(err));
  }

  get applyingSync() {
    return this.#pendingSyncEvents > 0 || this.#syncCaches.size > 0;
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
    for (const remoteId of this.#syncCaches.keys()) this.#finishSync(remoteId, false);
    this.#unsubscribe?.();
    this.#unsubscribe = undefined;
    void this.controlVm.controlCall(["mesh_close", this.#meshId]).catch(() => {});
  }
}
