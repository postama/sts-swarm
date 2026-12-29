import assert from "node:assert/strict";
import { readFile } from "node:fs/promises";
import test from "node:test";
import { TacticalExperience } from "./tactical_experience.mjs";
import { campaignSchemaFor, freshCampaignModel } from "./campaign_model.mjs";

function installExperiencePool(t) {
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
  return { pool, workers };
}

test("a timed-out slot retries on a fresh worker while the other slot keeps its worker", async (t) => {
  t.mock.timers.enable({ apis: ["setTimeout"] });
  const { pool, workers } = installExperiencePool(t);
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

test("model bytes are sent until each slot acknowledges its exact revision", async (t) => {
  const { pool, workers } = installExperiencePool(t);
  const bytes = new Uint8Array([1, 2, 3]).buffer;
  const manifest = (model_revision) => ({ model_revision });
  const run = async (slot, revision, index = 0) => {
    const pending = pool.run(slot, manifest(revision), index, bytes);
    return pending;
  };
  const reply = async (pending, worker, data = {}) => {
    worker.reply(data);
    await pending;
  };

  let pending = run(0, "r1");
  assert.equal(workers[0].job.modelBytes, bytes);
  await reply(pending, workers[0], { modelRevision: "r1" });
  pending = run(0, "r1", 1);
  assert.equal("modelBytes" in workers[0].job, false);
  await reply(pending, workers[0], { modelRevision: "r1" });

  pending = run(0, "r2", 2);
  assert.equal(workers[0].job.modelBytes, bytes);
  await reply(pending, workers[0], { modelRevision: "stale" });
  pending = run(0, "r2", 3);
  assert.equal(workers[0].job.modelBytes, bytes);
  await reply(pending, workers[0], { modelRevision: "r2" });

  const attestation = pool.attest();
  workers[0].reply({ engineVersion: "test", wasmSha256: "hash" });
  await attestation;
  pending = run(0, "r2", 31);
  assert.equal("modelBytes" in workers[0].job, false);
  await reply(pending, workers[0], { modelRevision: "r2" });

  for (const revision of [undefined, ""]) {
    pending = run(0, revision, 4);
    assert.equal(workers[0].job.modelBytes, bytes);
    await reply(pending, workers[0], { modelRevision: revision });
    pending = run(0, revision, 5);
    assert.equal(workers[0].job.modelBytes, bytes);
    await reply(pending, workers[0], { modelRevision: revision });
  }

  pending = run(0, "r3", 6);
  assert.equal(workers[0].job.modelBytes, bytes);
  await reply(pending, workers[0], { modelRevision: "r3" });

  pending = run(1, "r3", 7);
  assert.equal(workers[1].job.modelBytes, bytes);
  await reply(pending, workers[1], { modelRevision: "r3" });
  pending = run(0, "r3", 8);
  assert.equal("modelBytes" in workers[0].job, false);
  await reply(pending, workers[0], { modelRevision: "r3" });
  pending = run(1, "r3", 9);
  assert.equal("modelBytes" in workers[1].job, false);
  await reply(pending, workers[1], { modelRevision: "r3" });
});

test("a warm slot timeout retries with bytes on its replacement and preserves another slot", async (t) => {
  t.mock.timers.enable({ apis: ["setTimeout"] });
  const { pool, workers } = installExperiencePool(t);
  const manifest = { model_revision: "r1" };
  const bytes = new Uint8Array([4]).buffer;
  let pending = pool.run(0, manifest, 0, bytes);
  workers[0].reply({ modelRevision: "r1" });
  await pending;
  pending = pool.run(1, manifest, 0, bytes);
  workers[1].reply({ modelRevision: "r1" });
  await pending;

  const failed = pool.run(0, manifest, 1, bytes);
  assert.equal("modelBytes" in workers[0].job, false);
  t.mock.timers.tick(30 * 60_000);
  await Promise.resolve();
  assert.equal(workers[0].terminated, true);
  assert.equal(workers[2].job.modelBytes, bytes);
  workers[2].reply({ modelRevision: "r1" });
  await failed;

  pending = pool.run(1, manifest, 1, bytes);
  assert.equal("modelBytes" in workers[1].job, false);
  workers[1].reply({ modelRevision: "r1" });
  await pending;
});

test("rollout worker caches only successfully used revision bytes", async (t) => {
  const originalSelf = globalThis.self;
  const originalFetch = globalThis.fetch;
  const wasm = await readFile(new URL("./rust_wasm/spire_wasm_bg.wasm", import.meta.url));
  const responses = [];
  globalThis.self = { postMessage(data) { responses.push(data); } };
  globalThis.fetch = async (input) => String(input).includes("spire_wasm_bg.wasm")
    ? new Response(wasm, { status: 200 })
    : originalFetch(input);
  t.after(() => {
    if (originalSelf === undefined) delete globalThis.self;
    else globalThis.self = originalSelf;
    globalThis.fetch = originalFetch;
  });
  await import(`./tactical_experience_worker.mjs?test=${Date.now()}`);
  const worker = globalThis.self;
  const handler = worker.onmessage;
  const architecture = { width: 16, heads: 2, layers: 1 };
  const goodBytes = new Uint8Array(freshCampaignModel(77, campaignSchemaFor(architecture)));
  const manifest = (revision) => ({
    id: "worker-cache-test", model_revision: revision, start_seed: 77, simulations: 1,
    ascension: 0, phase: "eval", character: "ironclad", ...architecture,
  });
  const send = async (revision, modelBytes, index = 0) => {
    const before = responses.length;
    await handler({ data: { manifest: manifest(revision), index, modelBytes } });
    return responses[before];
  };

  const first = await send("r1", goodBytes);
  assert.equal(first.modelRevision, "r1");
  const warm = await send("r1", undefined, 1);
  assert.equal(warm.modelRevision, "r1");

  const miss = await send("r2", undefined, 2);
  assert.match(miss.error, /Missing model bytes/);
  assert.equal((await send("r1", undefined, 3)).modelRevision, "r1");

  const failedSwitch = await send("r2", new Uint8Array([1, 2, 3]), 4);
  assert.ok(failedSwitch.error);
  assert.equal((await send("r1", undefined, 5)).modelRevision, "r1");

  const switched = await send("r2", goodBytes, 6);
  assert.equal(switched.modelRevision, "r2");
  assert.equal((await send("r2", undefined, 7)).modelRevision, "r2");
});

test("attest does not send or acknowledge model bytes", async (t) => {
  const { pool, workers } = installExperiencePool(t);
  const attestation = pool.attest();
  assert.equal("modelBytes" in workers[0].job, false);
  workers[0].reply({ engineVersion: "test", wasmSha256: "hash" });
  await attestation;

  const bytes = new Uint8Array([7]).buffer;
  const rollout = pool.run(0, { model_revision: "r1" }, 0, bytes);
  assert.equal(workers[0].job.modelBytes, bytes);
  workers[0].reply({ modelRevision: "r1" });
  await rollout;
});
