import assert from "node:assert/strict";
import { test } from "node:test";
import { MeshRoom } from "./mesh_room.mjs";
import { encode, protocolVersion, wireMessage } from "./protocol.mjs";

const hello = (peer_id, runtime, engine_version) => ({
  peer_id, runtime, workers: runtime === "control_plane" ? 0 : 1, engine_version,
});

test("rejects mismatched engine hellos before sending a sync inventory", async (t) => {
  const sent = [];
  let connection;
  const webSocket = globalThis.WebSocket;
  globalThis.WebSocket = class {
    static OPEN = 1;
    readyState = 1;
    send() {}
    close() {}
  };
  globalThis.RTCPeerConnection = class {
    constructor() {
      connection = this;
    }
    createDataChannel() {
      return this.channel = { readyState: "open", send: (text) => sent.push(JSON.parse(text)) };
    }
    async createOffer() {}
    async setLocalDescription() {}
    close() {
      this.connectionState = "closed";
    }
  };
  globalThis.addEventListener = globalThis.removeEventListener = () => {};
  t.after(() => {
    globalThis.WebSocket = webSocket;
    delete globalThis.RTCPeerConnection;
    delete globalThis.addEventListener;
    delete globalThis.removeEventListener;
  });

  for (const local of ["control_plane", "popcorn"]) {
    for (const [remote, version] of [["control_plane", "old"], ["popcorn", "old"], ["control_plane", null]]) {
      sent.length = 0;
      const mesh = new MeshRoom({
        url: "ws://localhost/rooms/main", getIceServers: async () => [], replica: new Map(),
        hello: hello("local", local, "current"), rates: () => [], onChange() {},
        apply: () => assert.fail("Incompatible peers must never apply messages"), onError: assert.fail,
      });
      try {
        mesh.rtc.socket.onmessage({ data: JSON.stringify({ type: "peers", peers: ["remote"] }) });
        await new Promise(setImmediate);
        const body = hello("remote", remote, version);
        const data = version ? encode(wireMessage("hello", body)) :
          JSON.stringify({ ...body, type: "hello", protocol_version: protocolVersion });
        await connection.channel.onmessage({ data });
        assert.deepEqual(sent, [wireMessage("hello", hello("local", local, "current"))]);
        assert.equal(connection.connectionState, "closed");
        assert.deepEqual(mesh.rtc.connections(), []);
        assert.equal(mesh.ready.size, 0);
        assert.equal(mesh.engineMismatch, true);
      } finally {
        await mesh.enqueue(() => {});
        mesh.close();
      }
    }
  }
});
