import assert from "node:assert/strict";
import { test } from "node:test";
import { controlServiceWorker } from "./control_sw.mjs";

test("an engine-only rebuild changes the service worker cache name", () => {
  const assets = ["index-ui.js", "index-style.css"];
  const cacheName = (version) => {
    const source = controlServiceWorker(assets, version);
    assert.match(source, /"\/swarm-reference\.json"/);
    return JSON.parse(/^const cacheName = (.+);$/m.exec(source)[1]);
  };

  for (const version of ["a".repeat(64), "b".repeat(64)]) {
    assert.equal(cacheName(version), `spire-control-ui-${version.slice(0, 12)}-${assets.join("-")}`);
  }
});
