import assert from "node:assert/strict";
import test from "node:test";
import { engineVersion } from "./worker_pool.mjs";

test("the version probe releases its worker after success or failure", async () => {
  for (const fail of [false, true]) {
    const calls = [];
    const probe = engineVersion(() => ({
      diagnostics: () => "\nbeam diagnostics",
      vm: {
        boot: async () => calls.push("boot"),
        call: async (target, args) => {
          calls.push([target, args]);
          if (fail) throw new Error("call failed");
          return "engine";
        },
        deinit: () => calls.push("deinit"),
      },
    }));
    if (fail) await assert.rejects(probe, /call failed\nbeam diagnostics/);
    else assert.equal(await probe, "engine");
    assert.deepEqual(calls, ["boot", ["spire_swarm_worker", ["engine_version"]], "deinit"]);
  }
});
