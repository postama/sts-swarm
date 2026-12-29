import assert from "node:assert/strict";
import { readFile } from "node:fs/promises";
import { test } from "node:test";
import { gzipSync } from "node:zlib";
import { ReplayWorker } from "./replay.mjs";
import { encodeCampaignExperience } from "./campaign_experience.mjs";
import { sha256 } from "./blobs.mjs";
import { campaignSchemaFor, freshCampaignModel } from "./campaign_model.mjs";
import initWasm, { run_campaign, warmup_catalog } from "./rust_wasm/spire_wasm.js";

const bytes = (text) => new TextEncoder().encode(text);
let replayWorkerHandler;

async function replayFixture() {
  const wasmBytes = await readFile(new URL("./rust_wasm/spire_wasm_bg.wasm", import.meta.url));
  await initWasm({ module_or_path: wasmBytes });
  warmup_catalog();

  const seed = 101;
  const architecture = { width: 16, heads: 2, layers: 1 };
  const modelBytes = new Uint8Array(freshCampaignModel(seed, campaignSchemaFor(architecture)));
  const modelRevision = await sha256(modelBytes);
  const generated = JSON.parse(run_campaign(JSON.stringify({
    seed, simulations: 1, ascension: 0, evaluation: true, character: "ironclad", ...architecture,
  }), modelBytes));
  const manifest = {
    id: "replay-worker-test", model_revision: modelRevision, start_seed: seed, chunk_size: 1,
    character: "ironclad", simulations: 1, ascension: 0, phase: "eval", ...architecture,
  };
  const makeExperience = (raw) => encodeCampaignExperience(
    manifest, 0, gzipSync(Buffer.from(raw)).toString("base64"),
  );
  const experienceBytes = makeExperience(generated.raw);
  const result = { chunk_index: 0, digest: await sha256(experienceBytes), summary: generated.summary };
  const readBlob = async (digest) => digest === result.digest ? experienceBytes : modelBytes;
  return { seed, manifest, result, readBlob, generated, makeExperience };
}

async function installWorkerHarness(t, { holdFirst = false } = {}) {
  const originalWorker = globalThis.Worker;
  const originalSelf = globalThis.self;
  const originalFetch = globalThis.fetch;
  t.after(() => {
    globalThis.Worker = originalWorker;
    if (originalSelf === undefined) delete globalThis.self;
    else globalThis.self = originalSelf;
    globalThis.fetch = originalFetch;
  });
  const wasmBytes = await readFile(new URL("./rust_wasm/spire_wasm_bg.wasm", import.meta.url));
  const workers = [];
  let activeWorker;
  let handler;
  globalThis.self = {
    postMessage(data) {
      if (activeWorker?.terminated) return;
      activeWorker.responses.push(data);
      queueMicrotask(() => activeWorker?.onmessage?.({ data }));
    },
  };
  globalThis.fetch = async (input, init) => {
    if (String(input).includes("spire_wasm_bg.wasm")) return new Response(wasmBytes, { status: 200 });
    return originalFetch(input, init);
  };
  await import("./replay_worker.mjs");
  replayWorkerHandler = globalThis.self.onmessage ?? replayWorkerHandler;
  handler = replayWorkerHandler;
  globalThis.Worker = class {
    constructor() {
      this.terminated = false;
      this.responses = [];
      this.posted = Promise.withResolvers();
      this.isHeld = holdFirst && workers.length === 0;
      workers.push(this);
    }
    postMessage(data) {
      this.posted.resolve();
      if (this.isHeld) return;
      activeWorker = this;
      void handler({ data });
    }
    terminate() { this.terminated = true; }
  };
  return workers;
}

test("replay worker uses one response for playback and verification and rejects canonical mismatches without playback", async (t) => {
  const workers = await installWorkerHarness(t);
  const fixture = await replayFixture();
  const replay = new ReplayWorker();
  t.after(() => replay.close());

  const playback = await replay.inspect(fixture.manifest, fixture.result, fixture.seed, fixture.readBlob);
  assert.equal(workers[0].responses.length, 1, "playback emits exactly one response");
  const verified = await replay.inspect(fixture.manifest, fixture.result, fixture.seed, fixture.readBlob, { mode: "verify" });
  assert.equal(workers[0].responses.length, 2, "verification emits exactly one response and no floor updates");
  assert.equal(playback.verification, "recorded_actions");
  assert.equal(verified.verification, "experience_record");
  assert.deepEqual({ ...playback, verification: undefined }, { ...verified, verification: undefined });

  const hookNames = [];
  const originalHook = globalThis.__spireRustEngineHook;
  globalThis.__spireRustEngineHook = (name) => hookNames.push(name);
  t.after(() => {
    if (originalHook === undefined) delete globalThis.__spireRustEngineHook;
    else globalThis.__spireRustEngineHook = originalHook;
  });
  const altered = JSON.parse(fixture.generated.raw);
  altered[4].push("canonical-mismatch");
  const mismatchedBytes = fixture.makeExperience(JSON.stringify(altered));
  const mismatchedResult = { ...fixture.result, digest: await sha256(mismatchedBytes) };
  await assert.rejects(
    replay.inspect(fixture.manifest, mismatchedResult, fixture.seed, async () => mismatchedBytes, { mode: "verify" }),
    /Replay did not match the recorded campaign experience\./,
  );
  assert.equal(workers[0].terminated, false, "canonical mismatch keeps the warmed worker");
  assert.equal(hookNames.includes("playback"), false, "canonical mismatch does not run playback");
  assert.equal(workers[0].responses.length, 3, "mismatch also emits one response");
  assert.match(workers[0].responses[2].trace.error, /Replay did not match the recorded campaign experience\./);

  const afterMismatch = await replay.inspect(fixture.manifest, fixture.result, fixture.seed, fixture.readBlob);
  assert.equal(workers.length, 1, "the warmed worker handles the next inspection");
  assert.equal(afterMismatch.verification, "recorded_actions");
});

test("aborting an in-flight worker request terminates it and the next inspection starts a fresh worker", async (t) => {
  const workers = await installWorkerHarness(t, { holdFirst: true });
  const fixture = await replayFixture();
  const replay = new ReplayWorker();
  t.after(() => replay.close());

  const controller = new AbortController();
  const pending = replay.inspect(fixture.manifest, fixture.result, fixture.seed, fixture.readBlob, { signal: controller.signal });
  while (!workers.length) await new Promise((resolve) => setImmediate(resolve));
  await workers[0].posted.promise;
  controller.abort();
  await assert.rejects(pending, { name: "AbortError" });
  assert.equal(workers[0].terminated, true);

  const recovered = await replay.inspect(fixture.manifest, fixture.result, fixture.seed, fixture.readBlob);
  assert.equal(workers.length, 2);
  assert.equal(workers[1].terminated, false);
  assert.equal(workers[1].responses.length, 1);
  assert.equal(recovered.verification, "recorded_actions");
});

test("ReplayWorker checks experience and model digests before dispatch or caching", async (t) => {
  const originalWorker = globalThis.Worker;
  const workers = [];
  globalThis.Worker = class {
    constructor() { workers.push(this); }
    postMessage({ id }) { queueMicrotask(() => this.onmessage({ data: { id, trace: {} } })); }
    terminate() {}
  };
  const worker = new ReplayWorker();
  t.after(() => {
    worker.close();
    globalThis.Worker = originalWorker;
  });
  const experience = bytes("experience");
  const model = bytes("model");
  const manifest = { start_seed: 4, model_revision: await sha256(model), chunk_size: 1 };
  const result = { chunk_index: 0, digest: await sha256(experience) };
  await assert.rejects(worker.inspect(manifest, result, 4, async () => bytes("tampered"), { mode: "verify" }),
    /Experience SHA-256 mismatch\./);

  let modelReads = 0;
  const read = async (digest) => {
    if (digest === result.digest) return experience;
    modelReads++;
    return modelReads === 1 ? bytes("bad model") : model;
  };
  await assert.rejects(worker.inspect(manifest, result, 4, read, { mode: "verify" }), /Model SHA-256 mismatch\./);
  assert.equal(modelReads, 1);
  await worker.inspect(manifest, result, 4, read, { mode: "verify" });
  assert.equal(modelReads, 2, "the invalid model blob was not cached");
  assert.equal(workers.length, 1);
});

test("ReplayWorker observes aborts before and during blob reads and close aborts inspection", async () => {
  const worker = new ReplayWorker();
  const manifest = { start_seed: 4, model_revision: "model", chunk_size: 1 };
  const result = { chunk_index: 0, digest: "experience" };
  const controller = new AbortController();
  controller.abort();
  await assert.rejects(worker.inspect(manifest, result, 4, async () => assert.fail("read after abort"), { signal: controller.signal }),
    { name: "AbortError" });

  const reading = new AbortController();
  const pending = worker.inspect(manifest, result, 4, (_digest, signal) => new Promise((resolve, reject) => {
    signal.addEventListener("abort", () => reject(signal.reason), { once: true });
  }), { signal: reading.signal });
  reading.abort();
  await assert.rejects(pending, { name: "AbortError" });

  const closing = worker.inspect(manifest, result, 4, () => new Promise(() => {}));
  worker.close();
  await assert.rejects(closing, { name: "AbortError" });
});
