import assert from "node:assert/strict";
import test from "node:test";
import { TacticalExperience } from "./tactical_experience.mjs";

test("a timed-out slot retries on a fresh worker while the other slot keeps its worker", async (t) => {
  t.mock.timers.enable({ apis: ["setTimeout"] });
  const workers = [];
  globalThis.Worker = class {
    constructor() { workers.push(this); }
    terminate() { this.terminated = true; }
    postMessage(job) { this.job = job; }
    reply(data) { this.onmessage({ data }); }
  };
  t.after(() => { delete globalThis.Worker; });
  const pool = new TacticalExperience();
  t.after(() => pool.close());
  const manifest = { workload: "campaign_self_play", chunk_size: 1, simulations: 1, eval_runs: 0 };
  const first = pool.run(0, manifest, 4);
  const other = pool.run(1, manifest, 8);
  workers[1].reply({ summary: "other" });
  assert.deepEqual(await other, { summary: "other" });
  t.mock.timers.tick(30 * 60_000);
  await Promise.resolve();
  assert.equal(workers[0].terminated, true);
  assert.equal(workers[1].terminated, undefined);
  assert.deepEqual(workers[2].job, workers[0].job);
  workers[2].reply({ summary: "retried" });
  assert.deepEqual(await first, { summary: "retried" });
  assert.equal(pool.replacementBoots, 1);

  const failed = pool.run(0, manifest, 5);
  const rejected = assert.rejects(failed, /WASM failed twice/);
  workers[2].reply({ error: "WASM failed" });
  await Promise.resolve();
  workers[3].reply({ error: "WASM failed twice" });
  await rejected;
  assert.equal(workers[3].terminated, true);
  const healthy = pool.run(1, manifest, 9);
  assert.equal(workers.length, 4);
  workers[1].reply({ summary: "still healthy" });
  assert.deepEqual(await healthy, { summary: "still healthy" });
});
