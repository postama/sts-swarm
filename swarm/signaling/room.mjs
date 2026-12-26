// One room is a set of open sockets, with peer sessions attached to the sockets.
const id = (value) => typeof value === "string" && /^[A-Za-z0-9_-]{1,64}$/.test(value);
export const maxSignalBytes = 32 * 1024;

export function roomName(pathname) {
  return /^\/rooms\/([A-Za-z0-9_-]{1,64})$/.exec(pathname)?.[1];
}

function send(socket, message) {
  if (socket.readyState === 1) socket.send(JSON.stringify(message));
}

function engineUpdate(socket, engine_version, updating, from) {
  send(socket, { type: "engine_update", from, engine_version, updating });
}

export function receive(socket, text, sockets, session, attach, deployedEngineVersion = null) {
  if (typeof text !== "string") return socket.close(1003, "Text required");
  if (text === "ping") {
    if (socket.readyState === 1) socket.send("pong");
    return;
  }
  if (new TextEncoder().encode(text).length > maxSignalBytes) {
    return socket.close(1009, "Message too large");
  }
  let message;
  try {
    message = JSON.parse(text);
  } catch {
    return socket.close(1008, "Invalid JSON");
  }

  const peerId = (peer) => session(peer)?.peerId;
  const sender = peerId(socket);
  const peers = sockets.filter((peer) => peer !== socket && peer.readyState === 1 && peerId(peer));

  if (!sender && message?.type === "join" && id(message.peer_id) && id(message.reconnect_token)) {
    const { peer_id, engine_version, updating } = message;
    if ((engine_version !== undefined && !id(engine_version)) ||
        (updating !== undefined && typeof updating !== "boolean")) {
      return socket.close(1008, "Invalid signaling message");
    }
    const stale = peers.findIndex((peer) => peerId(peer) === message.peer_id);
    if (stale !== -1) {
      const previous = peers[stale];
      if (session(previous).token !== message.reconnect_token) {
        return socket.close(1008, "Peer ID in use");
      }
      // Detach first so the old socket's eventual close cannot announce a departure.
      attach(previous, null);
      previous.close(4001, "Signaling socket replaced");
      peers.splice(stale, 1);
    }
    attach(socket, {
      peerId: peer_id, token: message.reconnect_token, engineVersion: engine_version ?? null,
      updating: Boolean(updating), targetEngineVersion: null, lastAnnouncedVersion: null,
    });
    send(socket, { type: "peers", peers: peers.map(peerId) });
    for (const peer of peers) send(peer, { type: "peer_joined", peer_id: message.peer_id });
    const notified = new Set();
    if (id(deployedEngineVersion) && engine_version && engine_version !== deployedEngineVersion) {
      engineUpdate(socket, deployedEngineVersion, false);
      notified.add(deployedEngineVersion);
    }
    for (const peer of peers) {
      const other = session(peer);
      const target = other.targetEngineVersion ?? other.engineVersion;
      if (other.updating && target) {
        engineUpdate(socket, target, true, other.peerId);
        notified.add(target);
      }
    }
    for (const peer of peers) {
      const other = session(peer);
      if (!engine_version || !other.engineVersion || other.engineVersion === engine_version) continue;
      engineUpdate(peer, engine_version, false, peer_id);
      if (!other.updating && !notified.has(other.engineVersion)) {
        engineUpdate(socket, other.engineVersion, false, other.peerId);
        notified.add(other.engineVersion);
      }
    }
    return;
  }

  if (sender && message?.type === "engine_update" && id(message.engine_version) &&
      (message.updating === undefined || typeof message.updating === "boolean")) {
    const current = session(socket);
    const version = message.engine_version;
    const updating = Boolean(message.updating);
    if (current.lastAnnouncedVersion === version && current.updating === updating) return;
    attach(socket, {
      ...current, updating, targetEngineVersion: updating ? version : null,
      lastAnnouncedVersion: version,
    });
    for (const peer of peers) engineUpdate(peer, version, updating, sender);
    return;
  }

  if (sender && message?.type === "signal" && id(message.to) && validSignal(message.signal)) {
    const target = peers.find((peer) => peerId(peer) === message.to);
    if (target) send(target, { type: "signal", from: sender, signal: message.signal });
    return;
  }

  socket.close(1008, "Invalid signaling message");
}

function validSignal(signal) {
  const description = signal?.description;
  const candidate = signal?.candidate;
  if (description && !candidate) {
    return ["offer", "answer"].includes(description.type) && typeof description.sdp === "string";
  }
  return !description && typeof candidate?.candidate === "string";
}

export function leave(socket, sockets, session) {
  const sender = session(socket)?.peerId;
  if (!sender) return;
  const peers = [...sockets].filter((peer) => peer !== socket && peer.readyState === 1 && session(peer));
  if (peers.some((peer) => session(peer).peerId === sender)) return;
  for (const peer of peers) send(peer, { type: "peer_left", peer_id: sender });
}
