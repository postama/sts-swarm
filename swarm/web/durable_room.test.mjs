import assert from "node:assert/strict";
import test from "node:test";
import { sha256 } from "./blobs.mjs";
import { DurableRoom } from "./durable_room.mjs";
import { signAdmin } from "./protocol.mjs";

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

test("older learned manifests do not block recovery of current heuristic chunks", async (t) => {
  const { privateKey } = await crypto.subtle.generateKey("Ed25519", true, ["sign", "verify"]);
  const manifest = await signAdmin("manifest", {
    id: "current", workload: "combat", start_seed: 0, chunk_size: 1, chunk_count: 1, engine_version: "current",
  }, "main", privateKey);
  const latest = JSON.stringify(manifest);
  const legacy = JSON.stringify({ ...manifest, id: "legacy", engine_version: "old", workload: "tactical_self_play" });
  const entries = Object.fromEntries(await Promise.all([latest, legacy].map(async (json) =>
    [await sha256(new TextEncoder().encode(json)), json])));
  t.mock.method(globalThis, "fetch", async ({ pathname }) => pathname.endsWith("/index")
    ? Response.json(Object.fromEntries(Object.keys(entries).map((hash, i) => [i, hash])))
    : new Response(entries[pathname.split("/").at(-1)]));
  const room = new DurableRoom(new URL("wss://swarm.example/rooms/main"), { publicHex: "pin" }, "current");
  assert.deepEqual(await room.load(), [manifest]);
});
