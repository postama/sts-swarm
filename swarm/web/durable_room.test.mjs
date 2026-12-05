import assert from "node:assert/strict";
import test from "node:test";
import { DurableRoom } from "./durable_room.mjs";

test("DurableRoom stops polling and writing after the index returns 501", async (t) => {
  const fetch = t.mock.method(globalThis, "fetch", async () => new Response(null, { status: 501 }));
  const room = new DurableRoom(new URL("wss://swarm.example/rooms/main"), { publicHex: "pin" });
  assert.equal(await room.load(), null);
  assert.equal(room.unavailable, true);
  assert.equal(await room.load(), null);
  assert.equal(await room.persist({ type: "manifest", id: "experiment" }), false);
  assert.equal(fetch.mock.callCount(), 1);
  assert.equal(fetch.mock.calls[0].arguments[0].href, "https://swarm.example/rooms/main/index?admin=pin");
});

test("DurableRoom retries an index that returns 404", async (t) => {
  const fetch = t.mock.method(globalThis, "fetch", async () => new Response(null, { status: 404 }));
  const room = new DurableRoom(new URL("wss://swarm.example/rooms/main"), { publicHex: "pin" });
  assert.equal(await room.load(), null);
  assert.equal(room.unavailable, false);
  assert.equal(await room.load(), null);
  assert.equal(fetch.mock.callCount(), 2);
});
