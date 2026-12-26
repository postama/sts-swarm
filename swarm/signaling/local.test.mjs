import assert from "node:assert/strict";
import { once } from "node:events";
import { createServer } from "node:http";
import { test } from "node:test";
import { WebSocket } from "ws";
import { attachRelay } from "./local.mjs";

async function relayUrl(t, options) {
  const server = createServer();
  const relay = attachRelay(server, options);
  t.after(() => {
    for (const client of relay.clients) client.terminate();
    relay.close();
    server.close();
  });
  server.listen(0, "127.0.0.1");
  await once(server, "listening");
  return `ws://127.0.0.1:${server.address().port}/rooms/`;
}

async function connect(url) {
  const socket = new WebSocket(url);
  await once(socket, "open");
  return socket;
}

async function join(url, peer_id, peers, reconnect_token = crypto.randomUUID()) {
  const socket = await connect(url);
  const response = message(socket);
  socket.send(JSON.stringify({ type: "join", peer_id, reconnect_token }));
  assert.deepEqual(await response, { type: "peers", peers });
  return socket;
}

test("discovers room peers, relays only signaling, and reports departures", { timeout: 5000 }, async (t) => {
  const url = await relayUrl(t);
  const first = await join(url + "test", "first", []);
  const joined = message(first);
  const second = await join(url + "test", "second", ["first"]);
  assert.deepEqual(await joined, { type: "peer_joined", peer_id: "second" });
  const outsider = await join(url + "other", "outsider", []);
  const received = message(first);
  const signal = { description: { type: "offer", sdp: "test-sdp" } };
  outsider.send(JSON.stringify({ type: "signal", to: "first", signal }));
  second.send(JSON.stringify({ type: "signal", from: "spoof", to: "first", signal }));
  assert.deepEqual(await received, { type: "signal", from: "second", signal });

  const departed = message(first);
  const closed = once(second, "close");
  second.send(JSON.stringify({ type: "manifest", to: "first" }));
  assert.equal((await closed)[0], 1008);
  assert.deepEqual(await departed, { type: "peer_left", peer_id: "second" });
});

test("a matching reconnect token replaces the old socket without a false departure", { timeout: 5000 }, async (t) => {
  const url = await relayUrl(t) + "test";
  const observer = await join(url, "observer", []);
  const events = [];
  observer.on("message", (data) => events.push(JSON.parse(data)));
  const token = crypto.randomUUID();
  const previous = await join(url, "returning", ["observer"], token);

  const duplicate = await connect(url);
  const rejected = once(duplicate, "close");
  duplicate.send(JSON.stringify({ type: "join", peer_id: "returning", reconnect_token: crypto.randomUUID() }));
  const [code, reason] = await rejected;
  assert.equal(code, 1008);
  assert.equal(reason.toString(), "Peer ID in use");

  const pong = once(previous, "message");
  previous.send("ping");
  assert.equal((await pong)[0].toString(), "pong");

  const evicted = once(previous, "close");
  const replacement = await join(url, "returning", ["observer"], token);
  assert.equal((await evicted)[0], 4001);
  const received = message(replacement);
  const signal = { description: { type: "offer", sdp: "test-sdp" } };
  observer.send(JSON.stringify({ type: "signal", to: "returning", signal }));
  assert.deepEqual(await received, { type: "signal", from: "observer", signal });

  const departed = message(observer);
  replacement.close();
  assert.deepEqual(await departed, { type: "peer_left", peer_id: "returning" });
  assert.deepEqual(events, [
    { type: "peer_joined", peer_id: "returning" },
    { type: "peer_joined", peer_id: "returning" },
    { type: "peer_left", peer_id: "returning" },
  ]);
});

async function message(socket) {
  const [data] = await once(socket, "message");
  return JSON.parse(data);
}

function record(socket) {
  const events = [];
  socket.on("message", (data) => events.push(data.toString() === "pong" ? "pong" : JSON.parse(data)));
  return async () => {
    const reply = once(socket, "message");
    socket.send("ping");
    await reply;
    while (events.at(-1) !== "pong") await once(socket, "message");
    events.pop();
    return events.splice(0);
  };
}

function joinEngine(socket, peer_id, engine_version, reconnect_token = peer_id) {
  socket.send(JSON.stringify({ type: "join", peer_id, reconnect_token, engine_version }));
}

test("mixed engines exchange version notices and replay each updating peer", { timeout: 5000 }, async (t) => {
  const url = await relayUrl(t) + "mixed";
  const older = await connect(url);
  const oldEvents = record(older);
  joinEngine(older, "older", "v1");
  assert.deepEqual(await oldEvents(), [{ type: "peers", peers: [] }]);

  const newer = await connect(url);
  const newEvents = record(newer);
  joinEngine(newer, "newer", "v2");
  assert.deepEqual(await newEvents(), [
    { type: "peers", peers: ["older"] },
    { type: "engine_update", from: "older", engine_version: "v1", updating: false },
  ]);
  assert.deepEqual(await oldEvents(), [
    { type: "peer_joined", peer_id: "newer" },
    { type: "engine_update", from: "newer", engine_version: "v2", updating: false },
  ]);

  const update = { type: "engine_update", from: "older", engine_version: "v2", updating: true };
  older.send(JSON.stringify({ ...update, from: "spoofed" }));
  older.send(JSON.stringify(update));
  await oldEvents();
  assert.deepEqual(await newEvents(), [update]);

  const observer = await connect(url);
  const observerEvents = record(observer);
  joinEngine(observer, "observer", "v2");
  assert.deepEqual(await observerEvents(), [{ type: "peers", peers: ["older", "newer"] }, update]);
});

test("a reconnect receives the deployed engine only if its engine changed", { timeout: 5000 }, async (t) => {
  let deployed = "v1";
  const url = await relayUrl(t, { getEngineVersion: () => deployed }) + "reconnect";
  const first = await connect(url);
  const events = record(first);
  joinEngine(first, "worker", "v1");
  assert.deepEqual(await events(), [{ type: "peers", peers: [] }]);

  const uiOnly = await connect(url);
  const uiEvents = record(uiOnly);
  joinEngine(uiOnly, "worker", "v1");
  assert.deepEqual(await uiEvents(), [{ type: "peers", peers: [] }]);

  deployed = "v2";
  const returning = await connect(url);
  const returningEvents = record(returning);
  joinEngine(returning, "worker", "v1");
  assert.deepEqual(await returningEvents(), [
    { type: "peers", peers: [] },
    { type: "engine_update", engine_version: "v2", updating: false },
  ]);
});

test("rejects invalid engine fields on join and after admission", { timeout: 5000 }, async (t) => {
  const url = await relayUrl(t) + "validation";
  for (const engine_version of [false, "v/2"]) {
    const socket = await connect(url);
    const closed = once(socket, "close");
    socket.send(JSON.stringify({ type: "join", peer_id: "invalid", reconnect_token: "test", engine_version }));
    assert.equal((await closed)[0], 1008);
  }
  const worker = await join(url, "worker", []);
  const closed = once(worker, "close");
  worker.send(JSON.stringify({ type: "engine_update", engine_version: "v2", updating: 1 }));
  assert.equal((await closed)[0], 1008);
});

test("join cannot set a peer's updating state", { timeout: 5000 }, async (t) => {
  const url = await relayUrl(t) + "update-join";
  const worker = await connect(url);
  const workerEvents = record(worker);
  worker.send(JSON.stringify({
    type: "join", peer_id: "worker", reconnect_token: "test", engine_version: "v1", updating: true,
  }));
  assert.deepEqual(await workerEvents(), [{ type: "peers", peers: [] }]);

  const observer = await connect(url);
  const observerEvents = record(observer);
  joinEngine(observer, "observer", "v1");
  assert.deepEqual(await observerEvents(), [{ type: "peers", peers: ["worker"] }]);
});
