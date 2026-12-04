import assert from "node:assert/strict";
import { mkdtemp, rm } from "node:fs/promises";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { test } from "node:test";
import { handleDurability, sha256 } from "./durability.mjs";
import { diskStore } from "./storage_local.mjs";
import { encode, signAdmin, toHex, wireMessage } from "../web/protocol.mjs";

const keys = await crypto.subtle.generateKey("Ed25519", true, ["sign", "verify"]);
const admin = toHex(await crypto.subtle.exportKey("raw", keys.publicKey));
const manifest = await signAdmin("manifest", {
  id: "work", engine_version: "engine", workload: "combat", start_seed: 1, chunk_size: 1, chunk_count: 2,
}, "test", keys.privateKey);
const result = wireMessage("result", {
  manifest_id: manifest.id, chunk_index: 0, peer_id: "one", digest: "a".repeat(64),
  summary: { count: 1, wins: 1, losses: 0, truncated: 0, hp: 8, decisions: 15, act_ii: 0, act_iii: 0 },
});

test("hash checks, room isolation, and concurrent write-once indexes survive reopening the disk store", async (t) => {
  const directory = await mkdtemp(join(tmpdir(), "spire-store-"));
  t.after(() => rm(directory, { recursive: true, force: true }));
  let store = diskStore(directory);
  const request = (path, method = "GET", body) =>
    handleDurability(new Request(`http://localhost${path}?admin=${admin}`, { method, body }), store);
  const put = async (message) => {
    const json = encode(message);
    const hash = await sha256(new TextEncoder().encode(json));
    assert.equal((await request(`/blobs/${hash}`, "PUT", json)).status, 204);
    return hash;
  };

  const path = "/rooms/test/index";
  const manifestHash = await put(manifest);
  const forgedManifest = await put({ ...manifest, start_seed: 9 });
  assert.equal((await request(`${path}/work`, "PUT", forgedManifest)).status, 400);
  assert.equal((await request("/rooms/other/index/work", "PUT", manifestHash)).status, 400);
  const first = await put(result);
  const conflict = await put({ ...result, digest: "b".repeat(64) });
  assert.equal((await request(`/blobs/${manifestHash}`, "PUT", "different")).status, 400);
  assert.equal((await request(`${path}/work/0`, "PUT", first)).status, 409);
  assert.equal((await request(`${path}/work`, "PUT", manifestHash)).status, 204);
  assert.equal((await request(`${path}/work/1`, "PUT", first)).status, 400);

  const writes = await Promise.all([first, conflict].map((hash) => request(`${path}/work/0`, "PUT", hash)));
  assert.deepEqual(writes.map(({ status }) => status).sort(), [204, 409]);
  const winner = writes[0].status === 204 ? first : conflict;
  const matching = await put({ ...result, peer_id: "two", digest: winner === first ? result.digest : "b".repeat(64) });
  assert.equal((await request(`${path}/work/0`, "PUT", matching)).status, 204);

  const pause = await put(await signAdmin("lifecycle", { manifest_id: manifest.id, status: "paused", revision: 1 },
    "test", keys.privateKey));
  assert.equal((await request(`${path}/work/lifecycle`, "PUT", pause)).status, 204);

  store = diskStore(directory);
  assert.deepEqual(await (await request(path)).json(), {
    "work/manifest": manifestHash, "work/chunks/0": winner, "work/lifecycle-1-paused": pause,
  });
  assert.deepEqual(await (await request("/rooms/other/index")).json(), {});
  assert.equal((await (await request(`/blobs/${winner}`)).json()).digest, winner === first ? result.digest : "b".repeat(64));
  store = null;
  assert.equal((await request(path)).status, 501);
});
