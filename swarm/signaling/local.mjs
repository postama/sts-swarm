import { createServer } from "node:http";
import { pathToFileURL } from "node:url";
import { WebSocketServer } from "ws";
import { leave, maxSignalBytes, receive, roomName } from "./room.mjs";
import { roomAdmission } from "./invite.mjs";

export function attachRelay(server, { adminKey, getEngineVersion } = {}) {
  const relay = new WebSocketServer({ noServer: true, maxPayload: maxSignalBytes });
  const rooms = new Map();
  const sessions = new WeakMap();
  const session = (socket) => sessions.get(socket);
  const attach = (socket, value) => sessions.set(socket, value);

  server.on("upgrade", async (request, socket, head) => {
    const url = new URL(request.url, "http://localhost");
    const room = roomName(url.pathname);
    if (!room) {
      socket.end("HTTP/1.1 404 Not Found\r\nConnection: close\r\n\r\n");
      return;
    }
    if (adminKey !== undefined) {
      const denied = await roomAdmission(url, room, adminKey, request.headers.upgrade);
      if (denied) {
        socket.end(`HTTP/1.1 ${denied.status} Forbidden\r\nConnection: close\r\n\r\n`);
        return;
      }
      if (socket.destroyed) return;
    }

    relay.handleUpgrade(request, socket, head, (peer) => {
      if (!rooms.has(room)) rooms.set(room, new Set());
      const sockets = rooms.get(room);
      sockets.add(peer);
      peer.on("message", (data, binary) => {
        receive(peer, binary ? data : data.toString(), [...sockets], session, attach,
          typeof getEngineVersion === "function" ? getEngineVersion() : null);
      });
      peer.on("error", () => peer.terminate());
      peer.on("close", () => {
        sockets.delete(peer);
        leave(peer, sockets, session);
        if (sockets.size === 0) rooms.delete(room);
      });
    });
  });
  return relay;
}

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  const host = process.env.HOST ?? "127.0.0.1";
  const port = Number(process.env.PORT ?? "8787");
  const server = createServer((_request, response) => {
    response.writeHead(426).end("WebSocket required");
  });
  attachRelay(server);
  server.listen(port, host, () => console.log(`Signaling at ws://${host}:${server.address().port}/rooms/<room>`));
}
