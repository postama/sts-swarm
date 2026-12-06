const heartbeatInterval = 20_000;

export async function roomForbidden(signaling) {
  const url = new URL(signaling);
  url.protocol = url.protocol === "wss:" ? "https:" : "http:";
  try {
    const response = await fetch(url, { cache: "no-store", signal: AbortSignal.timeout(5000) });
    return response.status === 403;
  } catch {
    return false;
  }
}

export class RtcRoom {
  #peers = new Map();
  #present = new Set();
  #closed = false;
  #reconnect;
  #reconnectToken = crypto.randomUUID();
  #heartbeat;
  #reconcileTimer;

  constructor({ url, peerId, getInvite, getIceServers, onJoined, onOpen, onMessage, onClose, onLocked, onError }) {
    this.peerId = peerId;
    this.getIceServers = getIceServers;
    this.onOpen = onOpen;
    this.onMessage = onMessage;
    this.onClose = onClose;
    this.onLocked = onLocked;
    this.onError = onError;
    this.getInvite = getInvite;
    void this.#join(url, onJoined);
  }

  async #join(url, onJoined) {
    const address = new URL(url);
    try {
      const invite = this.getInvite && await this.getInvite();
      if (invite) address.searchParams.set("invite", invite);
      if (this.#closed) return;
      this.socket = new WebSocket(address);
    } catch (error) {
      if (!this.#closed) this.onError?.(error);
      return;
    }
    const socket = this.socket;
    let awaitingPong = false;
    let upgraded = false;
    socket.onopen = () => {
      upgraded = true;
      socket.send(JSON.stringify({
        type: "join", peer_id: this.peerId, reconnect_token: this.#reconnectToken,
      }));
      this.#heartbeat = setInterval(() => {
        if (awaitingPong) {
          disconnected();
          socket.close(4000, "Signaling heartbeat timed out");
        } else if (socket.readyState === WebSocket.OPEN) {
          awaitingPong = true;
          socket.send("ping");
        }
      }, heartbeatInterval);
    };
    socket.onmessage = ({ data }) => {
      if (data === "pong") {
        awaitingPong = false;
        return;
      }
      const message = JSON.parse(data);
      if (message.type === "peers") {
        this.joined = true;
        this.#present = new Set(message.peers);
        this.#reconcile();
        this.#reconcileTimer ??= setInterval(() => this.#reconcile(), 5000);
        onJoined();
      } else if (message.type === "peer_joined") {
        this.#present.add(message.peer_id);
        this.#reconcile();
      } else if (message.type === "signal") {
        const peer = this.#peers.get(message.from);
        const type = message.signal.description?.type;
        if (peer && type === "offer") {
          if (!peer.announced && peer.offering && this.peerId < message.from) {
            peer.ignoringOffer = true;
            return;
          }
          if (peer.announced || peer.offering) this.#drop(peer);
        }
        if (peer?.ignoringOffer) {
          if (!type) return;
          peer.ignoringOffer = false;
        }
        this.#enqueue(message.from, (remote) => this.#receiveSignal(remote, message.signal));
      } else if (message.type === "peer_left") {
        this.#present.delete(message.peer_id);
        // A direct channel can continue while signaling reconnects.
        const peer = this.#peers.get(message.peer_id);
        if (peer && peer.channel?.readyState !== "open") this.#drop(peer);
      }
    };
    const disconnected = socket.onclose = async () => {
      socket.onmessage = null;
      socket.onclose = null;
      this.joined = false;
      clearInterval(this.#heartbeat);
      this.#stopReconcile();
      for (const peer of this.#peers.values()) {
        if (!peer.announced) this.#drop(peer);
      }
      onJoined();
      if (!upgraded && !this.#closed && await roomForbidden(address)) this.lock();
      if (!this.#closed) this.#reconnect = setTimeout(() => this.#join(url, onJoined), 1000);
    };
  }

  #reconcile() {
    if (!this.joined) return;
    for (const remoteId of this.#present) {
      if (this.peerId < remoteId && !this.#peers.has(remoteId)) this.#offer(remoteId);
    }
  }

  #stopReconcile() {
    clearInterval(this.#reconcileTimer);
    this.#reconcileTimer = undefined;
  }

  #offer(remoteId) {
    this.#enqueue(remoteId, async (peer) => {
      const { connection } = peer;
      await connection.setLocalDescription(await connection.createOffer());
      this.#signal(peer, { description: connection.localDescription });
    }, true);
  }

  #signal(peer, signal) {
    if (this.#peers.get(peer.remoteId) !== peer) throw new Error("Peer connection closed");
    if (this.socket.readyState !== WebSocket.OPEN) throw new Error("Signaling socket closed");
    this.socket.send(JSON.stringify({ type: "signal", to: peer.remoteId, signal }));
  }

  #enqueue(remoteId, operation, initiate = false) {
    const peer = this.#peers.get(remoteId) ?? this.#connect(remoteId, initiate);
    peer.signaling = peer.signaling.then(() => {
      if (this.#peers.get(remoteId) === peer) return operation(peer);
    }).catch((error) => {
      if (this.#peers.get(remoteId) !== peer) return;
      console.warn("WebRTC negotiation failed", error);
      this.#drop(peer);
    });
  }

  #connect(remoteId, initiate) {
    const peer = { remoteId, pendingIce: [], offering: initiate };
    this.#peers.set(remoteId, peer);
    peer.negotiationTimeout = setTimeout(() => this.#drop(peer), 18_000);
    peer.signaling = this.#openConnection(peer, initiate);
    return peer;
  }

  async #openConnection(peer, initiate) {
    const iceServers = await this.getIceServers();
    const { remoteId } = peer;
    if (this.#peers.get(remoteId) !== peer) return;
    if (iceServers === null) {
      this.lock();
      return;
    }
    const connection = peer.connection = new RTCPeerConnection({ iceServers });
    connection.onicecandidate = ({ candidate }) => {
      if (!candidate || this.#peers.get(remoteId) !== peer) return;
      try {
        this.#signal(peer, { candidate: candidate.toJSON() });
      } catch {
        if (!peer.announced) this.#drop(peer);
      }
    };
    connection.onconnectionstatechange = () => {
      if (["failed", "closed"].includes(connection.connectionState)) this.#drop(peer);
    };
    connection.ondatachannel = ({ channel }) => this.#bind(peer, channel);
    if (initiate) this.#bind(peer, connection.createDataChannel("spire-swarm-v3"));
  }

  #bind(peer, channel) {
    peer.channel = channel;
    channel.onmessage = ({ data }) => this.onMessage(peer, data);
    channel.onclose = () => this.#drop(peer);
    const announce = () => {
      if (peer.announced || this.#peers.get(peer.remoteId) !== peer) return;
      clearTimeout(peer.negotiationTimeout);
      peer.announced = true;
      this.onOpen(peer);
    };
    channel.onopen = announce;
    if (channel.readyState === "open") announce();
  }

  async #receiveSignal(peer, { description, candidate }) {
    const { connection, pendingIce } = peer;
    if (description) {
      await connection.setRemoteDescription(description);
      peer.offering = false;
      for (const ice of pendingIce.splice(0)) await connection.addIceCandidate(ice);
      if (description.type === "offer") {
        await connection.setLocalDescription(await connection.createAnswer());
        this.#signal(peer, { description: connection.localDescription });
      }
    } else if (connection.remoteDescription) {
      await connection.addIceCandidate(candidate);
    } else {
      pendingIce.push(candidate);
    }
  }

  #drop(peer) {
    if (this.#peers.get(peer.remoteId) !== peer) return;
    this.#peers.delete(peer.remoteId);
    clearTimeout(peer.negotiationTimeout);
    peer.connection?.close();
    this.onClose(peer);
  }

  connections() {
    return [...this.#peers.values()].map(({ remoteId, connection, channel }) => ({
      peer: remoteId, ice: connection?.iceConnectionState, rtc: connection?.connectionState,
      channel: channel?.readyState, signaling: connection?.signalingState,
    }));
  }

  disconnect(peer) {
    this.#drop(peer);
  }

  reject(peer) {
    this.#present.delete(peer.remoteId);
    this.#drop(peer);
  }

  lock() {
    if (this.#closed) return;
    this.close();
    this.onLocked?.();
  }

  close() {
    this.#closed = true;
    this.joined = false;
    clearTimeout(this.#reconnect);
    clearInterval(this.#heartbeat);
    this.#stopReconcile();
    if (this.socket) {
      this.socket.onopen = null;
      this.socket.onmessage = null;
      this.socket.onclose = null;
      this.socket.close();
    }
    for (const peer of this.#peers.values()) this.#drop(peer);
    this.#present.clear();
  }

  async paths() {
    return Promise.all([...this.#peers.values()].filter(({ channel }) => channel?.readyState === "open")
      .map(async ({ connection, remoteId }) => {
        const stats = await connection.getStats();
        const transport = [...stats.values()].find((report) => report.selectedCandidatePairId);
        const pair = stats.get(transport?.selectedCandidatePairId);
        return {
          peer: remoteId,
          local: stats.get(pair?.localCandidateId)?.candidateType,
          remote: stats.get(pair?.remoteCandidateId)?.candidateType,
        };
      }));
  }
}
