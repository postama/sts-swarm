import assert from "node:assert/strict";
import { register } from "node:module";
import { test } from "node:test";
import { allowInvite, signInvite } from "./invite.mjs";

register(`data:text/javascript,${encodeURIComponent(`
  export function resolve(specifier, context, next) {
    if (specifier === "cloudflare:workers") {
      return { url: "data:text/javascript,export class DurableObject {}", shortCircuit: true };
    }
    return next(specifier, context);
  }
`)}`, import.meta.url);
const { default: worker } = await import("./worker.js");

const room = "launch_1";
const origin = "https://swarm.example";
const keys = await crypto.subtle.generateKey("Ed25519", true, ["sign", "verify"]);
const adminKey = Buffer.from(await crypto.subtle.exportKey("raw", keys.publicKey)).toString("hex");
const otherKeys = await crypto.subtle.generateKey("Ed25519", true, ["sign", "verify"]);
const exp = Date.now() + 60_000;
const valid = await signInvite({ room, exp }, keys.privateKey);
const expired = await signInvite({ room, exp: Date.now() }, keys.privateKey);
const wrongRoom = await signInvite({ room: "other", exp }, keys.privateKey);
const wrongKey = await signInvite({ room, exp }, otherKeys.privateKey);
const [payload, signature] = valid.split(".");
const tampered = `${payload}.${signature[0] === "A" ? "B" : "A"}${signature.slice(1)}`;

function url(path, invite) {
  const address = new URL(path, origin);
  if (invite !== undefined) address.searchParams.set("invite", invite);
  return address;
}

test("verifies a compact Ed25519 invite and rejects invalid claims and signatures", async () => {
  assert.equal(await allowInvite(url("/", valid), adminKey, room), true);
  assert.equal(await allowInvite(url("/", valid), adminKey.toUpperCase(), room), true);
  for (const token of [undefined, expired, wrongRoom, wrongKey, tampered, `${valid}=`]) {
    assert.equal(await allowInvite(url("/", token), adminKey, room), false);
  }
  assert.equal(await allowInvite(url("/", valid), ""), false);
});

test("the Worker gates room upgrades and the HTTP diagnostic request", async () => {
  const ROOMS = { getByName(name) {
    assert.equal(name, room);
    return { fetch: () => ({ status: 101 }) };
  } };
  const upgrade = { Upgrade: "websocket" };
  const request = (invite, headers = upgrade) => new Request(url(`/rooms/${room}`, invite), { headers });
  assert.equal((await worker.fetch(request(), { ROOMS })).status, 101);
  const env = { ROOMS, ALLOWED_ADMIN_KEY: adminKey };
  assert.equal((await worker.fetch(request(valid), env)).status, 101);
  for (const token of [undefined, expired, wrongRoom, wrongKey]) {
    assert.equal((await worker.fetch(request(token), { ALLOWED_ADMIN_KEY: adminKey })).status, 403);
  }
  const denied = await worker.fetch(request(undefined, {}), env);
  assert.equal(denied.status, 403);
  assert.equal(denied.headers.get("Access-Control-Allow-Origin"), "*");
  assert.equal((await worker.fetch(request(valid, {}), env)).status, 426);
});

test("the Worker gates same-origin TURN and accepts an invite for any room", async () => {
  const request = (invite, requestOrigin = origin) => new Request(url("/turn-credentials", invite), {
    headers: { Origin: requestOrigin },
  });
  assert.equal((await worker.fetch(request(), {})).status, 501);
  const env = { ALLOWED_ADMIN_KEY: adminKey };
  assert.equal((await worker.fetch(request(valid), env)).status, 501);
  assert.equal((await worker.fetch(request(wrongRoom), env)).status, 501);
  for (const token of [undefined, expired, wrongKey]) {
    assert.equal((await worker.fetch(request(token), env)).status, 403);
  }
  assert.equal((await worker.fetch(request(valid, "https://other.example"), env)).status, 403);
});
