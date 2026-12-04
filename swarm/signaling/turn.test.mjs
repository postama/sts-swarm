import assert from "node:assert/strict";
import { test } from "node:test";
import { roomDefaults, roomSettings } from "../web/mesh_room.mjs";
import { handleTurnCredentials } from "./turn.mjs";

const request = (method = "GET") => new Request("https://swarm.example/turn-credentials", { method });
const env = { TURN_KEY_ID: "test-key", TURN_KEY_API_TOKEN: "test-secret" };

test("unconfigured TURN and CORS preflight never contact the provider", async () => {
  const unexpectedFetch = () => assert.fail("Unexpected credential request");
  for (const config of [{}, { TURN_KEY_ID: env.TURN_KEY_ID }, { TURN_KEY_API_TOKEN: env.TURN_KEY_API_TOKEN }]) {
    const response = await handleTurnCredentials(request(), config, unexpectedFetch);
    assert.equal(response.status, 501);
    assert.equal(response.headers.get("Access-Control-Allow-Origin"), "*");
    assert.equal(response.headers.get("Cache-Control"), "no-store");
  }
  const preflight = await handleTurnCredentials(request("OPTIONS"), env, unexpectedFetch);
  assert.equal(preflight.status, 204);
  assert.equal(preflight.headers.get("Access-Control-Allow-Methods"), "GET, OPTIONS");
  assert.equal((await handleTurnCredentials(request("PUT"), env, unexpectedFetch)).status, 405);
});

test("requests one-hour credentials and returns only the ICE-server list", async () => {
  const iceServers = [
    { urls: ["stun:stun.example:3478"] },
    { urls: ["turns:turn.example:443"], username: "temporary-user", credential: "temporary-password" },
  ];
  const response = await handleTurnCredentials(request(), env, async (url, options) => {
    assert.equal(url, "https://rtc.live.cloudflare.com/v1/turn/keys/test-key/credentials/generate-ice-servers");
    assert.equal(options.method, "POST");
    assert.equal(options.headers.Authorization, "Bearer test-secret");
    assert.equal(options.headers["Content-Type"], "application/json");
    assert.deepEqual(JSON.parse(options.body), { ttl: 3600 });
    assert.equal(options.redirect, "manual");
    return Response.json({ iceServers, unrelated: "hidden" }, { status: 201 });
  });
  assert.equal(response.status, 200);
  assert.equal(response.headers.get("Access-Control-Allow-Origin"), "*");
  assert.equal(response.headers.get("Cross-Origin-Resource-Policy"), "cross-origin");
  assert.equal(response.headers.get("Cache-Control"), "no-store");
  assert.deepEqual(await response.json(), { iceServers });
});

test("handles invalid, failed and unreachable provider responses", async () => {
  for (const provider of [
    async () => new Response("sensitive provider error", { status: 401 }),
    async () => Response.redirect("https://redirect.example", 302),
    async () => Response.json({ result: "unexpected" }),
    async () => new Response("bad JSON"),
    async () => { throw new Error("offline"); },
  ]) {
    const response = await handleTurnCredentials(request(), env, provider);
    assert.equal(response.status, 502);
    assert.equal(response.headers.get("Cache-Control"), "no-store");
    assert.equal(await response.text(), "TURN credentials unavailable");
  }
});


test("automatic ICE uses the signaling host and respects local and manual connections", async (t) => {
  const iceServers = [{ urls: "turns:turn.example:443", username: "user", credential: "temporary" }];
  let response = () => Response.json({ iceServers });
  const fetch = t.mock.method(globalThis, "fetch", async () => response());
  const local = roomDefaults(new URL("http://127.0.0.1:8080"));
  assert.deepEqual((await roomSettings(local.signaling, "practice", "", local)).iceServers, []);
  const hosted = roomDefaults(new URL("https://swarm.example"), "wss://signal.example");
  assert.deepEqual((await roomSettings(hosted.signaling, "practice", "[]", hosted)).iceServers, []);
  assert.equal(fetch.mock.callCount(), 0);

  assert.deepEqual((await roomSettings(hosted.signaling, "practice", "", hosted)).iceServers, iceServers);
  assert.equal(fetch.mock.calls[0].arguments[0].href, "https://signal.example/turn-credentials");
  assert.equal(fetch.mock.calls[0].arguments[1].cache, "no-store");

  const fallback = [{ urls: "stun:stun.cloudflare.com:3478" }];
  for (const missing of [
    () => new Response(null, { status: 501 }),
    () => Response.json({ iceServers: [{}] }),
    () => { throw new Error("offline"); },
  ]) {
    response = missing;
    assert.deepEqual((await roomSettings(hosted.signaling, "practice", "", hosted)).iceServers, fallback);
  }
});
