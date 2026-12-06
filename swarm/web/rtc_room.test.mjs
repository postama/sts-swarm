import assert from "node:assert/strict";
import { test } from "node:test";
import { RtcRoom } from "./rtc_room.mjs";

test("pongs keep signaling alive and a missed pong reconnects with the same token", (t) => {
  t.mock.timers.enable({ apis: ["setTimeout", "setInterval"] });
  t.mock.property(globalThis, "WebSocket", class {
    static OPEN = 1;
    readyState = 1;
    sent = [];
    send(data) { this.sent.push(data); }
    close() { this.readyState = 2; }
  });
  const room = new RtcRoom({
    url: "ws://localhost/rooms/main", peerId: "b",
    onJoined() {}, onOpen() {}, onClose() {},
  });
  t.after(() => room.close());
  const first = room.socket;
  first.onopen();
  const join = JSON.parse(first.sent[0]);
  assert.match(join.reconnect_token, /^[0-9a-f-]{36}$/);
  first.onmessage({ data: '{"type":"peers","peers":[]}' });

  t.mock.timers.tick(20_000);
  assert.equal(first.sent.at(-1), "ping");
  first.onmessage({ data: "pong" });
  t.mock.timers.tick(20_000);
  assert.equal(first.sent.length, 3);
  assert.equal(room.joined, true);
  t.mock.timers.tick(20_000);
  assert.equal(first.readyState, 2);
  assert.equal(room.joined, false);

  t.mock.timers.tick(1000);
  assert.notEqual(room.socket, first);
  room.socket.onopen();
  assert.deepEqual(JSON.parse(room.socket.sent[0]), join);
});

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
