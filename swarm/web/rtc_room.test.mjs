import assert from "node:assert/strict";
import { test } from "node:test";
import { RtcRoom } from "./rtc_room.mjs";

test("drops stalled offers and reconciles only from the lower peer ID", async (t) => {
  t.mock.timers.enable({ apis: ["setTimeout", "setInterval"] });
  const sent = [];
  const connections = [];
  t.mock.method(console, "warn", () => {});
  t.mock.property(globalThis, "WebSocket", class {
    static OPEN = 1;
    readyState = 1;
    send(data) { sent.push(JSON.parse(data)); }
    close() {}
  });
  const original = globalThis.RTCPeerConnection;
  globalThis.RTCPeerConnection = class {
    constructor(options) {
      this.options = options;
      connections.push(this);
    }
    createDataChannel() { return { readyState: "connecting" }; }
    async createOffer() { return { type: "offer" }; }
    async setLocalDescription(description) {
      this.localDescription = description;
      this.signalingState = "have-local-offer";
    }
    close() { this.connectionState = "closed"; }
  };
  const room = new RtcRoom({
    url: "ws://localhost/rooms/main", peerId: "b", getIceServers: async () => [{ urls: "stun:stun.example" }],
    onJoined() {}, onOpen() {}, onClose() {},
  });
  t.after(() => {
    room.close();
    if (original) globalThis.RTCPeerConnection = original;
    else delete globalThis.RTCPeerConnection;
  });

  room.socket.onmessage({ data: JSON.stringify({ type: "peers", peers: ["a", "c"] }) });
  await new Promise(setImmediate);
  assert.deepEqual(sent.map(({ to }) => to), ["c"]);
  assert.equal(room.connections()[0].signaling, "have-local-offer");
  assert.deepEqual(connections[0].options.iceServers, [{ urls: "stun:stun.example" }]);

  t.mock.timers.tick(18_000);
  assert.equal(connections[0].connectionState, "closed");
  assert.deepEqual(room.connections(), []);

  room.socket.readyState = 3;
  t.mock.timers.tick(2000);
  await new Promise(setImmediate);
  assert.equal(connections[1].connectionState, "closed");
  assert.equal(sent.length, 1);
  assert.deepEqual(room.connections(), []);

  room.socket.readyState = 1;
  t.mock.timers.tick(5000);
  await new Promise(setImmediate);
  assert.deepEqual(sent.map(({ to }) => to), ["c", "c"]);
  assert.equal(room.connections().length, 1);
});
