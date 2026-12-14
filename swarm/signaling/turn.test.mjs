import assert from "node:assert/strict";
import { test } from "node:test";
import { roomDefaults, roomSettings } from "../web/room_config.mjs";
import { handleTurnCredentials } from "./turn.mjs";

const origin = "https://swarm.example";
const request = (method = "GET", headers = { "Sec-Fetch-Site": "same-origin" }) =>
  new Request(`${origin}/turn-credentials`, { method, headers });
const env = { TURN_KEY_ID: "test-key", TURN_KEY_API_TOKEN: "test-secret" };

test("cross-origin TURN requests never contact the provider", async () => {
  const unexpectedFetch = () => assert.fail("Unexpected credential request");
  for (const [method, headers] of [
    ["GET", {}],
    ["GET", { "Sec-Fetch-Site": "cross-site" }],
    ["GET", { "Sec-Fetch-Site": "same-site" }],
    ["GET", { Origin: "null" }],
    ["GET", { Origin: "https://third-party.example", "Sec-Fetch-Site": "same-origin" }],
    ["OPTIONS", { Origin: "https://third-party.example" }],
  ]) {
    const response = await handleTurnCredentials(request(method, headers), env, unexpectedFetch);
    assert.equal(response.status, 403);
    assert.equal(response.headers.get("Access-Control-Allow-Origin"), null);
    assert.equal(response.headers.get("Cache-Control"), "no-store");
  }
});

test("unconfigured TURN and unsupported methods never contact the provider", async () => {
  const unexpectedFetch = () => assert.fail("Unexpected credential request");
  for (const config of [{}, { TURN_KEY_ID: env.TURN_KEY_ID }, { TURN_KEY_API_TOKEN: env.TURN_KEY_API_TOKEN }]) {
    const response = await handleTurnCredentials(request(), config, unexpectedFetch);
    assert.equal(response.status, 501);
    assert.equal(response.headers.get("Access-Control-Allow-Origin"), null);
    assert.equal(response.headers.get("Cache-Control"), "no-store");
  }
  const preflight = await handleTurnCredentials(request("OPTIONS"), env, unexpectedFetch);
  assert.equal(preflight.status, 405);
  assert.equal((await handleTurnCredentials(request("PUT"), env, unexpectedFetch)).status, 405);
});

test("requests 24-hour credentials and returns the ICE servers and TTL", async () => {
  const iceServers = [
    { urls: ["stun:stun.example:3478"] },
    { urls: ["turns:turn.example:443"], username: "temporary-user", credential: "temporary-password" },
  ];
  const response = await handleTurnCredentials(request("GET", { Origin: origin }), env, async (url, options) => {
    assert.equal(url, "https://rtc.live.cloudflare.com/v1/turn/keys/test-key/credentials/generate-ice-servers");
    assert.equal(options.method, "POST");
    assert.equal(options.headers.Authorization, "Bearer test-secret");
    assert.equal(options.headers["Content-Type"], "application/json");
    assert.deepEqual(JSON.parse(options.body), { ttl: 86_400 });
    assert.equal(options.redirect, "manual");
    return Response.json({ iceServers, unrelated: "hidden" }, { status: 201 });
  });
  assert.equal(response.status, 200);
  assert.equal(response.headers.get("Access-Control-Allow-Origin"), null);
  assert.equal(response.headers.get("Cross-Origin-Resource-Policy"), "same-origin");
  assert.equal(response.headers.get("Cache-Control"), "no-store");
  assert.deepEqual(await response.json(), { iceServers, ttl: 86_400 });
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
  let response = () => Response.json({ iceServers, ttl: 86_400 });
  const fetch = t.mock.method(globalThis, "fetch", async () => response());
  const local = roomDefaults(new URL("http://127.0.0.1:8080"));
  assert.deepEqual(await roomSettings(local.signaling, "practice", "", local).getIceServers(), []);
  const hosted = roomDefaults(new URL("https://swarm.example"), "wss://signal.example");
  assert.deepEqual(await roomSettings(hosted.signaling, "practice", "[]", hosted).getIceServers(), []);
  assert.equal(fetch.mock.callCount(), 0);

  assert.deepEqual(await roomSettings(hosted.signaling, "practice", "", hosted).getIceServers(), iceServers);
  assert.equal(fetch.mock.calls[0].arguments[0].href, "https://signal.example/turn-credentials");
  assert.equal(fetch.mock.calls[0].arguments[1].cache, "no-store");

  const fallback = [{ urls: "stun:stun.cloudflare.com:3478" }];
  for (const missing of [
    () => new Response(null, { status: 501 }),
    () => Response.json({ iceServers: [{}] }),
    () => { throw new Error("offline"); },
  ]) {
    response = missing;
    assert.deepEqual(await roomSettings(hosted.signaling, "practice", "", hosted).getIceServers(), fallback);
  }
});

test("refreshes after half the TTL and shares concurrent refreshes", async (t) => {
  let now = 0;
  let calls = 0;
  t.mock.method(performance, "now", () => now);
  t.mock.method(globalThis, "fetch", async () => calls++ === 2 ? new Response(null, { status: 502 }) :
    Response.json({
      ttl: 86_400, iceServers: [{ urls: "turns:turn.example", username: String(calls), credential: "temporary" }],
    }));
  const { getIceServers } = roomSettings("wss://signal.example", "main", "", { hosted: true });
  const first = await getIceServers();
  now = 43_199_999;
  assert.equal(await getIceServers(), first);
  now++;
  const [second, concurrent] = await Promise.all([getIceServers(), getIceServers()]);
  assert.equal(second[0].username, "2");
  assert.equal(second, concurrent);
  now *= 2;
  assert.deepEqual(await getIceServers(), [{ urls: "stun:stun.cloudflare.com:3478" }]);
  assert.equal(calls, 3);
});

test("automatic same-origin TURN forwards the current invite and reports a denial", async (t) => {
  let invite = "initial.token";
  const hosted = roomDefaults(new URL(origin));
  const fetch = t.mock.method(globalThis, "fetch", async () => new Response(null, { status: 403 }));
  const { getIceServers } = roomSettings(hosted.signaling, "practice", "", hosted, () => invite);
  assert.equal(await getIceServers(), null);
  invite = "updated.token";
  assert.equal(await getIceServers(), null);
  assert.deepEqual(fetch.mock.calls.map(({ arguments: [url] }) => [url.pathname, url.searchParams.get("invite")]),
    [["/turn-credentials", "initial.token"], ["/turn-credentials", "updated.token"]]);
});
