import assert from "node:assert/strict";
import { test } from "node:test";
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
