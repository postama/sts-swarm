import assert from "node:assert/strict";
import { once } from "node:events";
import { createServer } from "node:http";
import { test } from "node:test";
import { WebSocket } from "ws";
import { attachRelay } from "./local.mjs";

test("discovers room peers, relays only signaling, and reports departures", { timeout: 5000 }, async (t) => {
  const server = createServer();
  const relay = attachRelay(server);
  t.after(() => {
    for (const client of relay.clients) client.terminate();
    relay.close();
    server.close();
  });
  server.listen(0, "127.0.0.1");
  await once(server, "listening");
  const url = `ws://127.0.0.1:${server.address().port}/rooms/`;

  async function join(room, peer_id, peers) {
    const socket = new WebSocket(url + room);
    await once(socket, "open");
    const response = message(socket);
    socket.send(JSON.stringify({ type: "join", peer_id }));
    assert.deepEqual(await response, { type: "peers", peers });
    return socket;
  }

  const first = await join("test", "first", []);
  const joined = message(first);
  const second = await join("test", "second", ["first"]);
  assert.deepEqual(await joined, { type: "peer_joined", peer_id: "second" });
  const outsider = await join("other", "outsider", []);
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

async function message(socket) {
  const [data] = await once(socket, "message");
  return JSON.parse(data);
}
