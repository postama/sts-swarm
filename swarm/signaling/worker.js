import { DurableObject } from "cloudflare:workers";
import { leave, receive, roomName } from "./room.mjs";

const peerId = (socket) => socket.deserializeAttachment();
const attach = (socket, id) => socket.serializeAttachment(id);

export default {
  fetch(request, env) {
    const room = roomName(new URL(request.url).pathname);
    if (!room) return new Response("Room not found", { status: 404 });
    if (request.headers.get("Upgrade")?.toLowerCase() !== "websocket") {
      return new Response("WebSocket required", { status: 426 });
    }
    return env.ROOMS.getByName(room).fetch(request);
  },
};

export class SignalingRoom extends DurableObject {
  fetch() {
    const [client, server] = Object.values(new WebSocketPair());
    this.ctx.acceptWebSocket(server);
    return new Response(null, { status: 101, webSocket: client });
  }

  webSocketMessage(socket, message) {
    receive(socket, message, this.ctx.getWebSockets(), peerId, attach);
  }

  webSocketClose(socket, code) {
    leave(socket, this.ctx.getWebSockets(), peerId);
    attach(socket, null);
    if (code >= 1000 && code < 5000 && ![1004, 1005, 1006, 1015].includes(code)) {
      socket.close(code);
    } else {
      socket.close();
    }
  }

  webSocketError(socket) {
    leave(socket, this.ctx.getWebSockets(), peerId);
    attach(socket, null);
    socket.close(1011, "Signaling socket error");
  }
}
