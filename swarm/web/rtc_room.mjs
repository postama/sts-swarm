export class RtcRoom {
  #peers = new Map();
  #present = new Set();
  #closed = false;
  #reconnect;

  constructor({ url, peerId, getIceServers, onJoined, onOpen, onMessage, onClose, onError }) {
    this.peerId = peerId;
    this.getIceServers = getIceServers;
    this.onOpen = onOpen;
    this.onMessage = onMessage;
    this.onClose = onClose;
    this.onError = onError;
    this.#join(url, onJoined);
  }

  #join(url, onJoined) {
    this.socket = new WebSocket(url);
    this.socket.onopen = () => this.#send({ type: "join", peer_id: this.peerId });
    this.socket.onmessage = ({ data }) => {
      const message = JSON.parse(data);
      if (message.type === "peers") {
        this.joined = true;
        this.#present = new Set(message.peers);
        for (const remoteId of this.#present) {
          if (!this.#peers.has(remoteId)) this.#offer(remoteId);
        }
        onJoined();
      } else if (message.type === "peer_joined") {
        this.#present.add(message.peer_id);
      } else if (message.type === "signal") {
        const peer = this.#peers.get(message.from);
        if (peer?.announced && message.signal.description?.type === "offer") this.#drop(peer, false);
        this.#enqueue(message.from, (remote) => this.#receiveSignal(remote, message.signal));
      } else if (message.type === "peer_left") {
        this.#present.delete(message.peer_id);
        // A direct channel can continue while signaling reconnects.
        const peer = this.#peers.get(message.peer_id);
        if (peer && peer.channel?.readyState !== "open") this.#drop(peer, false);
      }
    };
    this.socket.onclose = () => {
      this.joined = false;
      onJoined();
      if (!this.#closed) this.#reconnect = setTimeout(() => this.#join(url, onJoined), 1000);
    };
  }

  #offer(remoteId) {
    this.#enqueue(remoteId, async ({ connection }) => {
      await connection.setLocalDescription(await connection.createOffer());
      this.#signal(remoteId, { description: connection.localDescription });
    }, true);
  }

  #send(message) {
    if (this.socket.readyState === WebSocket.OPEN) this.socket.send(JSON.stringify(message));
  }

  #signal(remoteId, signal) {
    this.#send({ type: "signal", to: remoteId, signal });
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
    const peer = { remoteId, pendingIce: [] };
    this.#peers.set(remoteId, peer);
    peer.signaling = this.#openConnection(peer, initiate);
    return peer;
  }

  async #openConnection(peer, initiate) {
    const iceServers = await this.getIceServers();
    const { remoteId } = peer;
    if (this.#peers.get(remoteId) !== peer) return;
    const connection = peer.connection = new RTCPeerConnection({ iceServers });
    connection.onicecandidate = ({ candidate }) => {
      if (candidate) this.#signal(remoteId, { candidate: candidate.toJSON() });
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
      if (peer.announced) return;
      peer.announced = true;
      this.onOpen(peer);
    };
    channel.onopen = announce;
    if (channel.readyState === "open") announce();
  }

  async #receiveSignal({ connection, remoteId, pendingIce }, { description, candidate }) {
    if (description) {
      await connection.setRemoteDescription(description);
      for (const ice of pendingIce.splice(0)) await connection.addIceCandidate(ice);
      if (description.type === "offer") {
        await connection.setLocalDescription(await connection.createAnswer());
        this.#signal(remoteId, { description: connection.localDescription });
      }
    } else if (connection.remoteDescription) {
      await connection.addIceCandidate(candidate);
    } else {
      pendingIce.push(candidate);
    }
  }

  #drop(peer, retry = true) {
    if (this.#peers.get(peer.remoteId) !== peer) return;
    this.#peers.delete(peer.remoteId);
    peer.connection?.close();
    this.onClose(peer);
    if (retry && this.peerId < peer.remoteId) {
      setTimeout(() => {
        if (this.joined && this.#present.has(peer.remoteId) && !this.#peers.has(peer.remoteId)) {
          this.#offer(peer.remoteId);
        }
      }, 1000);
    }
  }

  connections() {
    return [...this.#peers.values()].map(({ remoteId, connection, channel }) => ({
      peer: remoteId, ice: connection?.iceConnectionState, rtc: connection?.connectionState,
      channel: channel?.readyState, signaling: connection?.signalingState,
    }));
  }

  reject(peer) {
    this.#drop(peer, false);
  }

  close() {
    this.#closed = true;
    this.joined = false;
    clearTimeout(this.#reconnect);
    this.socket.onmessage = null;
    this.socket.onclose = null;
    this.socket.close();
    for (const peer of this.#peers.values()) this.#drop(peer, false);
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
