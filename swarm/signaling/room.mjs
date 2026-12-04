// One room is a set of open sockets, with peer IDs attached to the sockets.
const id = (value) => typeof value === "string" && /^[A-Za-z0-9_-]{1,64}$/.test(value);
export const maxSignalBytes = 32 * 1024;

export function roomName(pathname) {
  return /^\/rooms\/([A-Za-z0-9_-]{1,64})$/.exec(pathname)?.[1];
}

function send(socket, message) {
  if (socket.readyState === 1) socket.send(JSON.stringify(message));
}

export function receive(socket, text, sockets, peerId, attach) {
  if (typeof text !== "string") return socket.close(1003, "Text required");
  if (new TextEncoder().encode(text).length > maxSignalBytes) {
    return socket.close(1009, "Message too large");
  }
  let message;
  try {
    message = JSON.parse(text);
  } catch {
    return socket.close(1008, "Invalid JSON");
  }

  const sender = peerId(socket);
  const peers = sockets.filter((peer) => peer !== socket && peer.readyState === 1 && peerId(peer));

  if (!sender && message?.type === "join" && id(message.peer_id)) {
    if (peers.some((peer) => peerId(peer) === message.peer_id)) {
      return socket.close(1008, "Peer ID in use");
    }
    attach(socket, message.peer_id);
    send(socket, { type: "peers", peers: peers.map(peerId) });
    for (const peer of peers) send(peer, { type: "peer_joined", peer_id: message.peer_id });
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

export function leave(socket, sockets, peerId) {
  const sender = peerId(socket);
  if (!sender) return;
  for (const peer of sockets) {
    if (peer !== socket && peerId(peer)) send(peer, { type: "peer_left", peer_id: sender });
  }
}
