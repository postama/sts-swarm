import assert from "node:assert/strict";
import { test } from "node:test";
import { runInNewContext } from "node:vm";
import { controlServiceWorker } from "./control_sw.mjs";

test("controlServiceWorker caches observer boot assets without compute or rust wasm assets", () => {
  const sw = controlServiceWorker(
    ["index-aaa.js", "observer-bbb.js", "session-ccc.js"],
    "1".repeat(64),
    ["/control_vm.mjs", "/out/index.mjs", "/out/worker.mjs", "/out/beam.wasm", "/out/otp/manifest.json"],
  );
  assert.match(sw, /"\/observer\.html"/);
  assert.match(sw, /"\/engine-version\.json"/);
  assert.match(sw, /"\/assets\/observer-bbb\.js"/);
  assert.match(sw, /"\/assets\/session-ccc\.js"/);
  assert.match(sw, /"\/control_vm\.mjs"/);
  assert.match(sw, /"\/out\/worker\.mjs"/);
  assert.match(sw, /"\/out\/beam\.wasm"/);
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
  let precached;
  runInNewContext(controlServiceWorker([], engineVersion, [], ["tactical_gpu.wgsl"]), {
    URL,
    self: {
      location: { origin },
      addEventListener: (name, handler) => handlers.set(name, handler),
      skipWaiting: () => {},
    },
    caches: { open: async () => ({
      addAll: (paths) => { precached = paths; },
      match: (key) => stored.get(key),
      put: (key, value) => stored.set(key, value),
    }) },
    fetch: async () => {
      if (!response) throw new Error("offline");
      return response;
    },
  });
  await new Promise((resolve) => handlers.get("install")({ waitUntil: resolve }));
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
  assert.equal(request(path.replace(engineVersion, "b".repeat(64))), undefined);
  assert.equal(request("/tactical_gpu.wgsl"), undefined);
});
