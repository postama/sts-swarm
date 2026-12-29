import assert from "node:assert/strict";
import { test } from "node:test";
import { runInNewContext } from "node:vm";
import { controlServiceWorker } from "./control_sw.mjs";

test("controlServiceWorker caches observer boot assets without compute or rust wasm assets", () => {
  const sw = controlServiceWorker(
    ["index-aaa.js", "observer-bbb.js", "session-ccc.js"],
    "1".repeat(64),
    [`/engine/${"1".repeat(64)}/control_vm.mjs`, `/engine/${"1".repeat(64)}/out/index.mjs`, `/engine/${"1".repeat(64)}/out/worker.mjs`, `/engine/${"1".repeat(64)}/out/beam.wasm`, `/engine/${"1".repeat(64)}/out/otp/manifest.json`],
  );
  assert.match(sw, /"\/observer\.html"/);
  assert.match(sw, /"\/engine-version\.json"/);
  assert.match(sw, /"\/assets\/observer-bbb\.js"/);
  assert.match(sw, /"\/assets\/session-ccc\.js"/);
  assert.match(sw, /"\/engine\/1111111111111111111111111111111111111111111111111111111111111111\/control_vm\.mjs"/);
  assert.match(sw, /"\/engine\/1111111111111111111111111111111111111111111111111111111111111111\/out\/worker\.mjs"/);
  assert.match(sw, /"\/engine\/1111111111111111111111111111111111111111111111111111111111111111\/out\/beam\.wasm"/);
  assert.doesNotMatch(sw, /"\/out\//);
  assert.equal(sw.includes("rust_wasm"), false);
  assert.equal(sw.includes("train_worker"), false);
});

test("pinned compute assets are cached on successful requests and available offline", async () => {
  const engineVersion = "a".repeat(64);
  const path = `/engine/${engineVersion}/tactical_gpu.wgsl`;
  const origin = "https://swarm.example";
  const handlers = new Map();
  const stored = new Map();
  let response = new Response("shader");
  const cookedPath = `/engine/${engineVersion}/out/index.mjs`;
  let precached;
  runInNewContext(controlServiceWorker([], engineVersion, [cookedPath], ["tactical_gpu.wgsl"]), {
    URL,
    self: {
      location: { origin },
      addEventListener: (name, handler) => handlers.set(name, handler),
      skipWaiting: () => {},
    },
    caches: { open: async () => ({
      addAll: (paths) => {
        precached = paths;
        for (const path of paths) stored.set(path, new Response("worker"));
      },
      match: (key) => stored.get(key),
      put: (key, value) => stored.set(key, value),
    }) },
    fetch: async () => {
      if (!response) throw new Error("offline");
      return response;
    },
  });
  await new Promise((resolve) => handlers.get("install")({ waitUntil: resolve }));
  assert.ok(precached.includes(cookedPath));
  assert.ok(!precached.includes("/out/index.mjs"));
  assert.ok(!precached.includes(path));
  function request(pathname) {
    let result;
    handlers.get("fetch")({
      request: { url: origin + pathname, method: "GET" },
      respondWith: (promise) => { result = promise; },
    });
    return result;
  }
  assert.equal(await (await request(path)).text(), "shader");
  response = new Response(null, { status: 404 });
  assert.equal((await request(path)).status, 404);
  response = null;
  assert.equal(await (await request(path)).text(), "shader");
  assert.equal(await (await request(cookedPath)).text(), "worker");
  assert.equal(request(path.replace(engineVersion, "b".repeat(64))), undefined);
  assert.equal(request("/tactical_gpu.wgsl"), undefined);
  assert.equal(request("/out/index.mjs"), undefined);
  assert.equal(request(`/engine/${"b".repeat(64)}/out/index.mjs`), undefined);
});
