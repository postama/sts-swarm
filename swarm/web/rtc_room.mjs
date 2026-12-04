export class RtcRoom {
  #peers = new Map();

  constructor({ url, peerId, iceServers, onJoined, onOpen, onMessage, onClose, onError }) {
    this.peerId = peerId;
    this.iceServers = iceServers;
    this.onOpen = onOpen;
    this.onMessage = onMessage;
    this.onClose = onClose;
    this.onError = onError;
    this.socket = new WebSocket(url);
    this.socket.onopen = () => this.#send({ type: "join", peer_id: peerId });
    this.socket.onmessage = ({ data }) => {
      const message = JSON.parse(data);
      if (message.type === "peers") {
        this.joined = true;
        for (const peer of message.peers) {
          this.#enqueue(peer, async ({ connection, remoteId }) => {
            await connection.setLocalDescription(await connection.createOffer());
            this.#signal(remoteId, { description: connection.localDescription });
          }, true);
        }
        onJoined();
      } else if (message.type === "signal") {
        this.#enqueue(message.from, (peer) => this.#receiveSignal(peer, message.signal));
      } else if (message.type === "peer_left") {
        // A direct channel can continue even when its signaling socket leaves.
        const peer = this.#peers.get(message.peer_id);
        if (peer && peer.channel?.readyState !== "open") this.#drop(peer);
      }
    };
    this.socket.onclose = ({ code, reason }) => {
      if (!this.joined) onError(new Error(`Signaling closed (${code}) ${reason}`));
    };
  }

  #send(message) {
    if (this.socket.readyState === WebSocket.OPEN) this.socket.send(JSON.stringify(message));
  }

  #signal(remoteId, signal) {
    this.#send({ type: "signal", to: remoteId, signal });
  }

  #enqueue(remoteId, operation, initiate = false) {
    let peer;
    try {
      peer = this.#peers.get(remoteId) ?? this.#connect(remoteId, initiate);
    } catch (error) {
      this.onError(error);
      return;
    }
    peer.signaling = peer.signaling.then(() => operation(peer)).catch((error) => {
      this.#drop(peer);
      this.onError(error);
    });
  }

  #connect(remoteId, initiate) {
    const connection = new RTCPeerConnection({ iceServers: this.iceServers });
    const peer = { remoteId, connection, pendingIce: [], signaling: Promise.resolve() };
    this.#peers.set(remoteId, peer);
    connection.onicecandidate = ({ candidate }) => {
      if (candidate) this.#signal(remoteId, { candidate: candidate.toJSON() });
    };
    connection.onconnectionstatechange = () => {
      if (["failed", "closed"].includes(connection.connectionState)) this.#drop(peer);
    };
    connection.ondatachannel = ({ channel }) => this.#bind(peer, channel);
    if (initiate) this.#bind(peer, connection.createDataChannel("spire-swarm-v1"));
    return peer;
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

  #drop(peer) {
    if (this.#peers.get(peer.remoteId) !== peer) return;
    this.#peers.delete(peer.remoteId);
    peer.connection.close();
    this.onClose(peer);
  }

  connections() {
    return [...this.#peers.values()].map(({ remoteId, connection, channel }) => ({
      peer: remoteId, ice: connection.iceConnectionState, rtc: connection.connectionState,
      channel: channel?.readyState, signaling: connection.signalingState,
    }));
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
