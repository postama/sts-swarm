import { DurableObject } from "cloudflare:workers";
import { durabilityPath, handleDurability, r2Store } from "./durability.mjs";
import { roomAdmission } from "./invite.mjs";
import { leave, receive, roomName } from "./room.mjs";
import { handleTurnCredentials } from "./turn.mjs";

const session = (socket) => socket.deserializeAttachment();
const attach = (socket, value) => socket.serializeAttachment(value);

export default {
  async fetch(request, env) {
    const url = new URL(request.url);
    const path = url.pathname;
    if (path === "/turn-credentials") return handleTurnCredentials(request, env);
    if (durabilityPath(path)) return handleDurability(request, r2Store(env.SWARM_BLOBS));
    const room = roomName(path);
    if (!room) {
      if (path === "/") {
        url.pathname = "/index.html";
        return env.ASSETS.fetch(new Request(url, request));
      }
      return env.ASSETS.fetch(request);
    }
    const denied = await roomAdmission(url, room, env.ALLOWED_ADMIN_KEY, request.headers.get("Upgrade"));
    return denied ?? env.ROOMS.getByName(room).fetch(request);
  },
};

export class SignalingRoom extends DurableObject {
  #deployedEngineVersion;

  constructor(ctx, env) {
    super(ctx, env);
    ctx.setWebSocketAutoResponse(new WebSocketRequestResponsePair("ping", "pong"));
  }

  fetch() {
    const [client, server] = Object.values(new WebSocketPair());
    this.ctx.acceptWebSocket(server);
    return new Response(null, { status: 101, webSocket: client });
  }

  async #readEngineVersion() {
    try {
      const response = await this.env.ASSETS?.fetch("https://assets/engine-version.json");
      if (!response?.ok) return null;
      const { engine_version } = await response.json();
      return typeof engine_version === "string" && /^[a-f0-9]{64}$/i.test(engine_version) ? engine_version : null;
    } catch {
      return null;
    }
  }

  async webSocketMessage(socket, message) {
    this.#deployedEngineVersion ??= this.#readEngineVersion();
    const version = await this.#deployedEngineVersion;
    receive(socket, message, this.ctx.getWebSockets(), session, attach, version);
  }

  webSocketClose(socket, code) {
    leave(socket, this.ctx.getWebSockets(), session);
    attach(socket, null);
    if (code >= 1000 && code < 5000 && ![1004, 1005, 1006, 1015].includes(code)) {
      socket.close(code);
    } else {
      socket.close();
    }
  }

  webSocketError(socket) {
    leave(socket, this.ctx.getWebSockets(), session);
    attach(socket, null);
    socket.close(1011, "Signaling socket error");
  }
}
