import assert from "node:assert/strict";
import { readFile } from "node:fs/promises";
import { test } from "node:test";
import { gzipSync } from "node:zlib";
import { sha256 } from "./blobs.mjs";
import { encodeCampaignExperience } from "./campaign_experience.mjs";
import { campaignSchemaFor, decodeCampaignModel, freshCampaignModel } from "./campaign_model.mjs";
import { waitFor, withChrome } from "./chrome.mjs";
import { createSharedDictionary, frameInputs, materializeFrame, packFrame } from "./experience_inputs.mjs";
import initWasm, { run_campaign, warmup_catalog } from "./rust_wasm/spire_wasm.js";
import { loadSwarmAssets, serve } from "./hosting.mjs";
import { StrategicTrainer } from "./strategic_trainer.mjs";
import { sumTacticalGradients, tacticalShardGradient } from "./tactical_shards.mjs";
import { TacticalTrainer } from "./tactical_trainer.mjs";

const wasmBytes = await readFile(new URL("./rust_wasm/spire_wasm_bg.wasm", import.meta.url));
await initWasm({ module_or_path: wasmBytes });
warmup_catalog();

const defaultArch = { width: 16, heads: 2, layers: 1 };
const defaultSchema = campaignSchemaFor(defaultArch);

// Reported losses can differ in their last few bits across runtimes.
const lossTolerance = 1e-12;

function assertLossClose(actual, expected, label) {
  assert.ok(
    Number.isFinite(actual) && Math.abs(actual - expected) <= lossTolerance,
    `${label}: expected ${actual} to be within ${lossTolerance} of ${expected}`,
  );
}

function assertEpochLossesClose(epochs, expected, label) {
  assert.equal(epochs.length, expected.length, `${label} epoch count`);
  expected.forEach((loss, index) => {
    assertLossClose(epochs[index]?.[0], loss, `${label} epoch ${index + 1} loss`);
  });
}

let workerLoaded = false;
let workerHandler = null;
let currentListener = null;

async function runTrainWorker({ model, chunks, seed, manifest }) {
  if (!workerLoaded) {
    globalThis.self = {
      postMessage(msg) {
        currentListener?.(msg);
      },
    };
    await import("./train_worker.mjs");
    workerHandler = globalThis.self.onmessage;
    workerLoaded = true;
  }
  const progress = [];
  const done = Promise.withResolvers();
  currentListener = (msg) => {
    if (msg.error) done.reject(new Error(msg.error));
    else if (msg.epoch) progress.push(msg);
    else done.resolve(msg);
  };
  try {
    await workerHandler({ data: { model: model.slice(0), chunks, seed, manifest } });
    const result = await done.promise;
    return { result, progress };
  } finally {
    currentListener = null;
  }
}

async function makeRoundChunks({ seriesId, round, rounds, startSeed, count, modelBytes,
  replayRounds = 3, character = "all", architecture = defaultArch, learningRate = 0.003 }) {
  const modelRevision = await sha256(modelBytes);
  const modelU8 = new Uint8Array(modelBytes);
  const manifest = {
    id: `${seriesId}:r${round}`,
    series_id: seriesId,
    round,
    rounds,
    phase: "train",
    workload: "campaign_self_play",
    chunk_size: 1,
    chunk_count: count,
    start_seed: startSeed,
    ascension: 0,
    character,
    simulations: 1,
    ...architecture,
    learning_rate: learningRate,
    tactical_replay_rounds: replayRounds,
    strategic_replay_rounds: 1,
    model_revision: modelRevision,
  };
  const chunks = [];
  for (let i = 0; i < count; i++) {
    const seed = startSeed + i;
    const { raw, summary } = JSON.parse(
      run_campaign(
        JSON.stringify({ seed, simulations: 1, ascension: 0, evaluation: false, character, ...architecture }),
        modelU8,
      ),
    );
    const gz = gzipSync(Buffer.from(raw, "utf8")).toString("base64");
    chunks.push({
      bytes: encodeCampaignExperience(manifest, i, gz),
      manifest,
      result: { chunk_index: i, summary },
      raw,
    });
  }
  return { manifest, chunks };
}

test("single-round multi-character training matches authoritative baseline digests and losses", async () => {
  const modelBytes = freshCampaignModel(101, defaultSchema);
  const { manifest, chunks } = await makeRoundChunks({
    seriesId: "parity-single",
    round: 1,
    rounds: 1,
    startSeed: 101,
    count: 4,
    modelBytes,
    replayRounds: 1,
  });
  const { result, progress } = await runTrainWorker({
    model: modelBytes,
    chunks: chunks.map(({ bytes, manifest: m, result: r }) => ({ bytes: bytes.slice(), manifest: m, result: r })),
    seed: manifest.start_seed,
    manifest,
  });

  const modelDigest = await sha256(result.bytes);
  const analyticsDigest = await sha256(result.analyticsBytes);

  assert.equal(progress.length, 6);
  assert.deepEqual(progress.map((p) => [p.brain, p.epoch]), [
    ["Strategic", 1], ["Strategic", 2], ["Strategic", 3],
    ["Tactical", 1], ["Tactical", 2], ["Tactical", 3],
  ]);

  assert.equal(result.examples, 254);
  assert.equal(result.optimizer_steps, 48);
  assert.equal(result.strategic_examples, 35);
  assert.equal(result.strategic_optimizer_steps, 9);
  assert.equal(modelDigest, "32b5972b58c7ca6779c233416fbf563e9b15305e36ebdb2ceef49387b0499012");
  assert.equal(analyticsDigest, "9e7ef4c33d41d6d818c240be3844af1ddd245ece563e17ba608cd09d847469bf");
  assertLossClose(result.initial_loss, 1.886796579179259, "Tactical initial loss");
  assertEpochLossesClose(result.epochs, [
    1.3973307577171308,
    1.3628177233473326,
    1.2427641351112364,
  ], "Tactical");
  assertLossClose(result.strategic_initial_loss, 0.150741255090503, "Strategic initial loss");
  assertEpochLossesClose(result.strategic_epochs, [
    0.028314236910332743,
    -0.0012513916468902297,
    -0.006294147890566462,
  ], "Strategic");
});

test("three-round replay continuing from trained optimizer state matches authoritative baseline", async () => {
  const fresh = freshCampaignModel(201, defaultSchema);
  const r1 = await makeRoundChunks({ seriesId: "parity-3r", round: 1, rounds: 3, startSeed: 201, count: 4, modelBytes: fresh });
  const trained1 = await runTrainWorker({
    model: fresh,
    chunks: r1.chunks.map(({ bytes, manifest: m, result: r }) => ({ bytes: bytes.slice(), manifest: m, result: r })),
    seed: r1.manifest.start_seed,
    manifest: r1.manifest,
  });
  const m1 = trained1.result.bytes;
  const decoded1 = decodeCampaignModel(m1, defaultSchema);
  assert(decoded1.tactical.optimizer.step > 0);
  assert(decoded1.strategic.optimizer.step > 0);

  const r2 = await makeRoundChunks({ seriesId: "parity-3r", round: 2, rounds: 3, startSeed: 205, count: 4, modelBytes: m1 });
  const r3 = await makeRoundChunks({ seriesId: "parity-3r", round: 3, rounds: 3, startSeed: 209, count: 4, modelBytes: m1 });
  const allChunks = [...r1.chunks, ...r2.chunks, ...r3.chunks].map(({ bytes, manifest: m, result: r }) => ({
    bytes: bytes.slice(),
    manifest: m,
    result: r,
  }));

  const trained3 = await runTrainWorker({
    model: m1,
    chunks: allChunks,
    seed: r3.manifest.start_seed,
    manifest: r3.manifest,
  });

  const modelDigest = await sha256(trained3.result.bytes);
  const analyticsDigest = await sha256(trained3.result.analyticsBytes);

  assert.equal(modelDigest, "c7884c19b22f83b80c616351d0cada2e0b488122c1808c0fafa00d7d7a2411e7");
  assert.equal(analyticsDigest, "149d261b1814e0911131f290638d656cfa73bbe464723886dacffd186777bf7e");
  assert.equal(trained3.result.examples, 619);
  assert.equal(trained3.result.optimizer_steps, 165);
  assert.equal(trained3.result.strategic_examples, 11);
  assert.equal(trained3.result.strategic_optimizer_steps, 9);
  assertLossClose(trained3.result.initial_loss, 1.5697083244500214, "Tactical initial loss");
  assertEpochLossesClose(trained3.result.epochs, [
    1.2418004196393293,
    1.1708638146870198,
    1.1349071732098313,
  ], "Tactical");
  assertLossClose(trained3.result.strategic_initial_loss, 0.015807879452068963, "Strategic initial loss");
  assertEpochLossesClose(trained3.result.strategic_epochs, [
    0.004615669479887513,
    -0.003094441682710003,
    -0.006747035141825589,
  ], "Strategic");
});

test("truncated current-round campaigns skip Strategic updates while training Tactical", async () => {
  const modelBytes = freshCampaignModel(301, defaultSchema);
  const { manifest, chunks } = await makeRoundChunks({
    seriesId: "parity-trunc",
    round: 1,
    rounds: 1,
    startSeed: 301,
    count: 2,
    modelBytes,
    replayRounds: 1,
  });

  const truncatedChunks = chunks.map(({ manifest: m, result: r, raw }, idx) => {
    const record = JSON.parse(raw);
    const [seed, summary, strategic, tactical, dictionary, analytics, diagnostics] = record;
    const truncSummary = { ...summary, truncated: 1, losses: 0, wins: 0 };
    const truncStrategic = strategic.map((row) => row[1]);
    const truncAnalytics = { ...analytics, killed_by: null };
    const truncDiagnostics = {
      ...diagnostics,
      status: "decision_limit",
      strategic: { ...diagnostics.strategic, trained: 0 },
    };
    const gz = gzipSync(
      Buffer.from(
        JSON.stringify([seed, truncSummary, truncStrategic, tactical, dictionary, truncAnalytics, truncDiagnostics]),
        "utf8",
      ),
    ).toString("base64");
    return {
      bytes: encodeCampaignExperience(m, idx, gz),
      manifest: m,
      result: { chunk_index: idx, summary: truncSummary },
    };
  });

  const { result, progress } = await runTrainWorker({
    model: modelBytes,
    chunks: truncatedChunks,
    seed: manifest.start_seed,
    manifest,
  });

  assert.equal(result.strategic_examples, 0);
  assert.equal(result.strategic_initial_loss, 0);
  assert.deepEqual(result.strategic_epochs, []);
  assert.equal(result.strategic_optimizer_steps, 0);
  assert(result.examples > 0);
  assert.equal(progress.length, 3);
  assert.equal(progress.every((p) => p.brain === "Tactical"), true);
  const truncRollup = JSON.parse(new TextDecoder().decode(result.analyticsBytes));
  const truncTotal = Object.values(truncRollup.by_character)
    .reduce((sum, entry) => sum + (entry.diagnostics.by_status.decision_limit ?? 0), 0);
  assert.equal(truncTotal, 2);
});

test("invalid data in the last frame of the replay window fails before any epoch progress", async () => {
  const modelBytes = freshCampaignModel(401, defaultSchema);
  const { manifest, chunks } = await makeRoundChunks({
    seriesId: "parity-invalid",
    round: 1,
    rounds: 1,
    startSeed: 401,
    count: 3,
    modelBytes,
    replayRounds: 1,
  });

  const corruptCases = [
    {
      name: "bad tactical visit policy",
      mutate: (record) => {
        const combat = record[3][record[1].combats - 1];
        combat.frames.at(-1)[1][0] = 2.5;
      },
      pattern: /Invalid Tactical visit policy/,
    },
    {
      name: "bad dictionary token reference",
      mutate: (record) => {
        const combat = record[3][record[1].combats - 1];
        combat.frames.at(-1)[0][0][0][1] = 999999;
      },
      pattern: /Invalid mechanics token reference/,
    },
    {
      name: "bad entity feature NaN",
      mutate: (record) => {
        const combat = record[3][record[1].combats - 1];
        combat.frames.at(-1)[0][0][0][0][0] = 1e9;
      },
      pattern: /Invalid board-once feature/,
    },
    {
      name: "bad action join weight",
      mutate: (record) => {
        const combat = record[3][record[1].combats - 1];
        const candidate = combat.frames.at(-1)[0][2].find((c) => c[2].length > 0);
        if (candidate) candidate[2][0][2] = 0.5;
        else combat.frames.at(-1)[0][2][0][2].push([0, 0, 0.5]);
      },
      pattern: /Invalid action join weights/,
    },
    {
      name: "bad strategic behavior probability",
      mutate: (record) => {
        if (record[2].length > 0) record[2].at(-1)[2] = 0;
      },
      pattern: /Invalid campaign Strategic decision/,
    },
  ];

  for (const { name, mutate, pattern } of corruptCases) {
    const lastIdx = chunks.length - 1;
    const record = JSON.parse(chunks[lastIdx].raw);
    if (name === "bad strategic behavior probability" && record[2].length === 0) continue;
    mutate(record);
    const gz = gzipSync(Buffer.from(JSON.stringify(record), "utf8")).toString("base64");
    const mutatedChunks = chunks.map(({ bytes, manifest: m, result: r }, i) => (
      i === lastIdx
        ? { bytes: encodeCampaignExperience(m, i, gz), manifest: m, result: r }
        : { bytes: bytes.slice(), manifest: m, result: r }
    ));

    let emittedProgress = 0;
    const prevListener = currentListener;
    await assert.rejects(async () => {
      const done = Promise.withResolvers();
      currentListener = (msg) => {
        if (msg.error) done.reject(new Error(msg.error));
        else if (msg.epoch) emittedProgress++;
        else done.resolve(msg);
      };
      await workerHandler({ data: { model: modelBytes.slice(0), chunks: mutatedChunks, seed: manifest.start_seed, manifest } });
      await done.promise;
    }, pattern, name);
    currentListener = prevListener;
    assert.equal(emittedProgress, 0, `${name} must not emit epoch progress before failing`);
  }
});

test("packFrame + materializeFrame produces bit-for-bit identical tensors and deduplicates dictionaries", async () => {
  const modelBytes = freshCampaignModel(501, defaultSchema);
  const { chunks } = await makeRoundChunks({
    seriesId: "parity-pack",
    round: 1,
    rounds: 1,
    startSeed: 501,
    count: 4,
    modelBytes,
    replayRounds: 1,
  });

  const shared = createSharedDictionary(defaultSchema);
  let totalRawDictEntries = 0;
  let checkedFrames = 0;

  for (const { raw } of chunks) {
    const [, summary, , tactical, dictionary] = JSON.parse(raw);
    totalRawDictEntries += dictionary.length;
    const resolve = shared.forEpisode(dictionary);
    for (const combat of tactical.slice(0, summary.combats)) {
      for (const [frame] of combat.frames.slice(0, 5)) {
        const expected = frameInputs(frame, defaultSchema, dictionary);
        const packed = packFrame(frame, resolve);
        const actual = materializeFrame(packed, shared.entries);
        assert.deepEqual(actual, expected);
        checkedFrames++;
      }
    }
  }
  const sealed = shared.seal();
  assert(checkedFrames > 0);
  assert(sealed.length < totalRawDictEntries, `expected deduplicated dictionary (${sealed.length} < ${totalRawDictEntries})`);
});

test("Tactical shards reduce before one Adam step with fixed partition order", async (t) => {
  const model = freshCampaignModel(601, defaultSchema);
  const { chunks: [{ raw }] } = await makeRoundChunks({
    seriesId: "parity-shards", round: 1, rounds: 1, startSeed: 601, count: 1, modelBytes: model,
  });
  const [, summary, , tactical, dictionary] = JSON.parse(raw);
  const shared = createSharedDictionary(defaultSchema);
  const resolve = shared.forEpisode(dictionary);
  const frames = tactical.slice(0, summary.combats).flatMap(({ value, frames }) =>
    frames.map(([frame, policy]) => ({ packed: packFrame(frame, resolve), label: Float32Array.from([...policy, ...value]) })));
  assert(frames.length > 16);
  const batch = frames.slice(1, 16);
  const entries = shared.seal();
  const { weights } = decodeCampaignModel(model, defaultSchema).tactical;

  const parent = new TacticalTrainer(defaultSchema, weights);
  parent.gradient.set(tacticalShardGradient(parent, frames.slice(0, 16), entries).gradient);
  parent.step(1 / 16);
  const state = () => new TacticalTrainer(defaultSchema, parent.weights.slice(), structuredClone(parent.optimizer));
  const serial = state();
  for (const { packed, label } of batch) serial.forward(materializeFrame(packed, entries), [label], true);
  const serialGradient = serial.gradient.slice();
  serial.step(1 / batch.length);

  function update(partitions) {
    const trainer = state();
    const shards = partitions.map((frames) => tacticalShardGradient(state(), frames, entries));
    const count = sumTacticalGradients(trainer.gradient, shards);
    assert.equal(count, batch.length);
    const gradient = trainer.gradient.slice();
    trainer.step(1 / count);
    return { gradient, weights: trainer.weights, optimizer: trainer.optimizer };
  }

  assert.deepEqual(update([batch]), { gradient: serialGradient, weights: serial.weights, optimizer: serial.optimizer });
  const partitions = [batch.slice(0, 4), batch.slice(4, 9), batch.slice(9)];
  const parallel = update(partitions);
  assert.deepEqual(update(partitions), parallel);
  assert.equal(parallel.optimizer.step, parent.optimizer.step + 1);
  for (const [actual, expected, tolerance] of [
    [parallel.gradient, serialGradient, 5e-6 * batch.length],
    [parallel.weights, serial.weights, 1e-4],
    [parallel.optimizer.first, serial.optimizer.first, 1e-6],
    [parallel.optimizer.second, serial.optimizer.second, 1e-6],
  ]) {
    const maxError = actual.reduce((max, value, index) => Math.max(max, Math.abs(value - expected[index])), 0);
    assert(maxError <= tolerance, `maximum error ${maxError} exceeds ${tolerance}`);
    t.diagnostic(`max error ${maxError} (tolerance ${tolerance})`);
  }
});

test("lazy trainer epochs materialize one example at a time and preserve exact index shuffle", async () => {
  const modelBytes = freshCampaignModel(601, defaultSchema);
  const { chunks } = await makeRoundChunks({
    seriesId: "parity-lazy",
    round: 1,
    rounds: 1,
    startSeed: 601,
    count: 2,
    modelBytes,
    replayRounds: 1,
  });

  const sharedT = createSharedDictionary(defaultSchema);
  const sharedS = createSharedDictionary(defaultSchema.strategic);
  const tRefs = [];
  const sRefs = [];
  for (const { raw } of chunks) {
    const [, summary, strategic, tactical, dictionary] = JSON.parse(raw);
    const resolveT = sharedT.forEpisode(dictionary);
    for (const combat of tactical.slice(0, summary.combats)) {
      for (const [frame, policy] of combat.frames.slice(0, 10)) {
        tRefs.push({ packed: packFrame(frame, resolveT), label: Float32Array.from([...policy, ...combat.value]) });
      }
    }
    if (!summary.truncated) {
      const resolveS = sharedS.forEpisode(dictionary);
      for (const [frame, selected, behavior] of strategic.slice(0, 5)) {
        sRefs.push({ packed: packFrame(frame, resolveS), selected, behavior, value: [0.5, 0], advantage: 0.1 * (sRefs.length + 1) });
      }
    }
  }
  const tEntries = sharedT.seal();
  const sEntries = sharedS.seal();

  const decoded = decodeCampaignModel(modelBytes, defaultSchema);
  const tTrainer = new TacticalTrainer(defaultSchema, decoded.tactical.weights.slice(), undefined, 0.003);
  let activeT = 0;
  let peakT = 0;
  const origTForward = tTrainer.forward.bind(tTrainer);
  tTrainer.forward = (inputs, labels, gradients) => {
    try {
      return origTForward(inputs, labels, gradients);
    } finally {
      activeT--;
    }
  };
  const tDataset = {
    length: tRefs.length,
    get(i) {
      activeT++;
      peakT = Math.max(peakT, activeT);
      return { inputs: materializeFrame(tRefs[i].packed, tEntries), labels: [tRefs[i].label] };
    },
  };
  tTrainer.epoch(tDataset, 777, 4);
  assert.equal(peakT, 1, "TacticalTrainer should materialize at most 1 example at a time");
  assert.equal(activeT, 0);

  if (sRefs.length >= 2) {
    const sTrainer = new StrategicTrainer(defaultSchema.strategic, decoded.strategic.weights.slice(), undefined, 0.003);
    let activeS = 0;
    let peakS = 0;
    const origSForward = TacticalTrainer.prototype.forward;
    sTrainer.forward = function (...args) {
      return origSForward.apply(this, args);
    };
    const origSuper = Object.getPrototypeOf(StrategicTrainer.prototype).forward;
    let wrappedS = false;
    const sDataset = {
      length: sRefs.length,
      advantage(i) {
        return sRefs[i].advantage;
      },
      get(i) {
        activeS++;
        peakS = Math.max(peakS, activeS);
        const r = sRefs[i];
        return {
          inputs: materializeFrame(r.packed, sEntries),
          selected: r.selected,
          behavior: r.behavior,
          value: r.value,
          advantage: r.advantage,
        };
      },
    };
    TacticalTrainer.prototype.forward = function (...args) {
      try {
        return origSuper.apply(this, args);
      } finally {
        if (wrappedS) activeS--;
      }
    };
    try {
      wrappedS = true;
      sTrainer.epoch(sDataset, 777, 2);
    } finally {
      wrappedS = false;
      TacticalTrainer.prototype.forward = origSuper;
    }
    assert.equal(peakS, 1, "StrategicTrainer should materialize at most 1 example at a time");
    assert.equal(activeS, 0);
  }
});

test("rejects duplicate chunks, out-of-window rounds, missing current chunks, and eval phase", async () => {
  const modelBytes = freshCampaignModel(701, defaultSchema);
  const { manifest, chunks } = await makeRoundChunks({
    seriesId: "parity-window",
    round: 1,
    rounds: 1,
    startSeed: 701,
    count: 2,
    modelBytes,
    replayRounds: 1,
  });
  const base = chunks.map(({ bytes, manifest: m, result: r }) => ({ bytes: bytes.slice(), manifest: m, result: r }));

  await assert.rejects(
    runTrainWorker({ model: modelBytes, chunks: [base[0], { ...base[0], bytes: base[0].bytes.slice() }], seed: 701, manifest }),
    /outside its replay window/,
  );
  await assert.rejects(
    runTrainWorker({ model: modelBytes, chunks: [base[0]], seed: 701, manifest }),
    /Missing current-round campaign experience/,
  );
  await assert.rejects(
    runTrainWorker({ model: modelBytes, chunks: base, seed: 701, manifest: { ...manifest, phase: "eval" } }),
    /Training requires train-phase experience/,
  );
});

test("Chrome trains through the pinned worker on hardware WebGPU and caches its engine assets", { timeout: 240_000 }, async (t) => {
  const files = await loadSwarmAssets(true);
  const { engine_version: engineVersion, trainer_sha256: trainerSha } = JSON.parse(files.get("/engine-version.json").raw);
  const prefix = `/engine/${engineVersion}`;
  const trainerPath = `${prefix}/train_worker.mjs`;
  const gpuFiles = ["tactical_gpu.mjs", "tactical_gpu_program.mjs", "tactical_gpu.wgsl"];
  for (const name of gpuFiles) {
    const root = files.get(`/${name}`);
    assert.deepEqual(files.get(`${prefix}/${name}`).raw, root.raw);
    assert.deepEqual(root.raw, await readFile(new URL(name, import.meta.url)));
  }
  files.set("/gpu-test.html", {
    type: "text/html",
    raw: Buffer.from(`<script>
      window.swarmStatus = () => ({});
      window.runFit = async (path, model, manifest, bytes, result, pin) => {
        const worker = new Worker(path, { type: "module" });
        const progress = [];
        let timeout;
        try {
          return await new Promise((resolve, reject) => {
            timeout = setTimeout(() => reject(new Error("Training worker timed out for " + path)), 60_000);
            worker.onerror = (event) => reject(new Error(event.message));
            worker.onmessage = ({ data }) => {
              if (data.epoch) progress.push(data);
              else resolve({ ...data, progress, bytes: data.bytes && new Uint8Array(data.bytes).toBase64(),
                analyticsBytes: data.analyticsBytes && new Uint8Array(data.analyticsBytes).toBase64() });
            };
            worker.postMessage({ model: Uint8Array.fromBase64(model).buffer, seed: manifest.start_seed,
              manifest, chunks: [{ manifest, bytes: Uint8Array.fromBase64(bytes), result }], expectedEngineVersion: pin });
          });
        } finally {
          clearTimeout(timeout);
          worker.terminate();
        }
      };
    </script>`),
  });
  files.set("/gpu-test-worker.mjs", {
    type: "text/javascript",
    raw: Buffer.from(`
      const mode = new URL(location.href).searchParams.get("mode");
      if (mode === "fallback") {
        GPU.prototype.requestAdapter = async () => ({
          info: { isFallbackAdapter: true },
          requestDevice() { throw new Error("Fallback adapter was used"); },
        });
      } else {
        let device;
        const telemetry = { dispatches: 0, created: 0, destroyed: 0, deviceDestroyed: false };
        function observe(target, key, before) {
          const original = target[key];
          target[key] = function (...args) {
            before(this, ...args);
            return original.apply(this, args);
          };
        }
        observe(GPUDevice.prototype, "createBuffer", (current) => { device = current; telemetry.created++; });
        observe(GPUDevice.prototype, "destroy", () => { telemetry.deviceDestroyed = true; });
        observe(GPUBuffer.prototype, "destroy", () => { telemetry.destroyed++; });
        if (mode === "hardware") {
          Object.defineProperty(GPUSupportedLimits.prototype, "maxComputeWorkgroupsPerDimension", { get: () => 16 });
        }
        observe(GPUComputePassEncoder.prototype, "dispatchWorkgroups", (_, x, y) => {
          telemetry.dispatches++;
          if (y > 1) telemetry.tiledDispatch = true;
        });
        if (mode === "lost") {
          observe(GPUQueue.prototype, "submit", () => { if (!telemetry.deviceDestroyed) device.destroy(); });
        } else if (mode === "uncaptured") {
          observe(GPUQueue.prototype, "submit", () => {
            device.dispatchEvent(new GPUUncapturedErrorEvent("uncapturederror", {
              error: new GPUValidationError("injected uncaptured error"),
              cancelable: true,
            }));
          });
        }
        const post = self.postMessage.bind(self);
        self.postMessage = (data, transfer) => post(data.epoch ? data : { ...data, telemetry }, transfer);
      }
      import ${JSON.stringify(trainerPath)};
    `),
  });

  const requests = [];
  let offline = false;
  const { server, origin } = await serve(files, {
    handleRequest(request, response) {
      if (!request.url.startsWith(prefix)) return false;
      requests.push(request.url);
      if (!offline) return false;
      response.destroy();
      return true;
    },
  });

  try {
    await withChrome(undefined, async (devtools) => {
      const { sessionId } = await devtools.open(`${origin}/gpu-test.html`);
      const evaluate = (code) => devtools.evaluate(sessionId, code);
      const adapter = await evaluate(`(async () => {
        const adapter = await navigator.gpu?.requestAdapter({ powerPreference: "high-performance" });
        return adapter && { fallback: adapter.info.isFallbackAdapter, vendor: adapter.info.vendor,
          architecture: adapter.info.architecture };
      })()`);
      assert.equal(adapter?.fallback, false, "Chrome must expose a hardware WebGPU adapter");
      t.diagnostic(JSON.stringify(adapter));
      await evaluate(`navigator.serviceWorker.register("/control-sw.js").then(() => true)`);
      await waitFor(() => evaluate("Boolean(navigator.serviceWorker.controller)"), "Service Worker claims the test page");
      assert.deepEqual(requests, [], "observer shell installation leaves compute assets on demand");

      async function workload(architecture, learningRate, model, round = 1) {
        const schema = campaignSchemaFor(architecture);
        const { manifest, chunks: [{ bytes, result }] } = await makeRoundChunks({
          seriesId: "live-webgpu", round, rounds: 2, startSeed: 101, count: 1, character: "ironclad",
          modelBytes: model, architecture, learningRate,
        });
        const fit = (path, pin) => evaluate(`runFit(...${JSON.stringify([
          path, new Uint8Array(model).toBase64(), manifest, bytes.toBase64(), result, pin,
        ])})`);
        return { fit, schema };
      }

      function closeEnough(actual, expected, label, maxAbs, relativeL2) {
        let max = 0, worst = 0, squaredError = 0, squaredReference = 0;
        for (const [i, value] of actual.entries()) {
          const error = value - expected[i];
          if (Math.abs(error) > max) {
            max = Math.abs(error);
            worst = i;
          }
          squaredError += error ** 2;
          squaredReference += expected[i] ** 2;
        }
        const relative = Math.sqrt(squaredError / Math.max(squaredReference, 1e-30));
        t.diagnostic(`${label} max abs ${max} at ${worst}, relative L2 ${relative}`);
        assert.ok(max <= maxAbs && relative <= relativeL2, label);
      }

      async function compare({ fit, schema }, gpuPath, pin, initialStep) {
        const cpu = await fit("/gpu-test-worker.mjs?mode=fallback");
        const gpu = await fit(gpuPath, pin);
        assert.equal(cpu.error, undefined);
        assert.equal(gpu.error, undefined);
        if (pin) assert.deepEqual([gpu.__pinned.trainerUrl, gpu.__pinned.engineVersion, gpu.__pinned.trainerSha256],
          [trainerPath, engineVersion, trainerSha]);
        assert.equal(gpu.optimizer_steps, initialStep + 3 * Math.ceil(cpu.examples / 16));
        assert.equal(gpu.optimizer_steps, cpu.optimizer_steps);
        assert.equal(gpu.examples, cpu.examples);
        assert.equal(gpu.analyticsBytes, cpu.analyticsBytes);
        assert.ok(gpu.strategic_examples > 0);
        assert.equal(gpu.strategic_optimizer_steps, cpu.strategic_optimizer_steps);
        assert.deepEqual(gpu.progress.map(({ brain, epoch }) => [brain, epoch]),
          cpu.progress.map(({ brain, epoch }) => [brain, epoch]));
        closeEnough([gpu.initial_loss, ...gpu.epochs.map(([loss]) => loss)],
          [cpu.initial_loss, ...cpu.epochs.map(([loss]) => loss)], "Tactical loss", 1e-4, 1e-4);

        const cpuModel = decodeCampaignModel(Uint8Array.fromBase64(cpu.bytes), schema);
        const gpuModel = decodeCampaignModel(Uint8Array.fromBase64(gpu.bytes), schema);
        assert.deepEqual(gpuModel.strategic, cpuModel.strategic);
        const a = gpuModel.tactical;
        const b = cpuModel.tactical;
        assert.equal(a.optimizer.step, b.optimizer.step);
        assert.notEqual(gpu.bytes, cpu.bytes, "hardware kernels produced the Tactical update");
        closeEnough(a.optimizer.first, b.optimizer.first, "Tactical Adam first moment", 1e-5, 1e-4);
        closeEnough(a.optimizer.second, b.optimizer.second, "Tactical Adam second moment", 3e-7, 1e-4);
        // Adam amplifies rounding noise on biases whose gradients nearly cancel.
        closeEnough(a.weights, b.weights, "Tactical weights", 0.05, 0.01);
        let offset = 0;
        for (const { name, shape } of schema.weights) {
          const end = offset + shape.reduce((size, dimension) => size * dimension, 1);
          if (!/^(mechanics_scores|board_\d+_key|policy_logits)\.bias$/.test(name)) {
            for (let i = offset; i < end; i++) {
              assert.ok(Math.abs(a.weights[i] - b.weights[i]) <= 0.001, `${name} weight ${i - offset}`);
            }
          }
          offset = end;
        }
        return { cpu, gpu };
      }

      const narrow = { width: 8, heads: 2, layers: 2 };
      const initial = await workload(narrow, 0.012, freshCampaignModel(101, campaignSchemaFor(narrow)));
      const { cpu, gpu } = await compare(initial, "/gpu-test-worker.mjs?mode=hardware", undefined, 0);
      assert.ok(gpu.telemetry.dispatches > 0);
      assert.equal(gpu.telemetry.tiledDispatch, true);
      assert.ok(gpu.telemetry.created > 0);
      assert.equal(gpu.telemetry.created, gpu.telemetry.destroyed);
      assert.equal(gpu.telemetry.deviceDestroyed, true);

      const cpuBytes = Uint8Array.fromBase64(cpu.bytes);
      const roundTrip = await evaluate(`(async () => {
        const { openTacticalGpu, TacticalGpuTrainer } = await import("${prefix}/tactical_gpu.mjs");
        const { encodeBrowserModel } = await import("${prefix}/browser_model.mjs");
        const { campaignSchemaFor, decodeCampaignModel, encodeCampaignModel } = await import("${prefix}/campaign_model.mjs");
        const schema = campaignSchemaFor(${JSON.stringify(narrow)});
        const { tactical, strategic } = decodeCampaignModel(Uint8Array.fromBase64("${cpu.bytes}"), schema);
        const gpu = await openTacticalGpu();
        const trainer = new TacticalGpuTrainer(gpu, schema, tactical, 0.012);
        try {
          const { weights, optimizer } = await trainer.checkpoint();
          return new Uint8Array(encodeCampaignModel(
            encodeBrowserModel(strategic.weights, strategic.optimizer, schema.strategic),
            encodeBrowserModel(weights, optimizer, schema),
          )).toBase64();
        } finally {
          trainer.destroy();
          gpu.device.destroy();
        }
      })()`);
      assert.equal(roundTrip, cpu.bytes, "CPU SWC2 and Adam state survive GPU upload/readback byte-for-byte");

      const resumed = await workload(narrow, 0.012, cpuBytes, 2);
      const online = await compare(resumed, trainerPath, engineVersion, cpu.optimizer_steps);
      for (const name of [...gpuFiles, "engine-version.json", "train_worker.mjs"]) {
        assert.ok(requests.includes(`${prefix}/${name}`), `loaded pinned ${name}`);
      }
      offline = true;
      try {
        const cached = await resumed.fit(trainerPath, engineVersion);
        assert.equal(cached.error, undefined);
        assert.equal(cached.bytes, online.gpu.bytes);
      } finally {
        offline = false;
      }

      for (const mode of ["lost", "uncaptured"]) {
        const failure = await initial.fit(`/gpu-test-worker.mjs?mode=${mode}`);
        assert.match(failure.error, mode === "lost"
          ? /Tactical WebGPU training failed.*(?:lost|destroyed)/i
          : /Tactical WebGPU training failed.*injected uncaptured error/);
        assert.equal(failure.bytes, undefined);
        assert.equal(failure.telemetry.deviceDestroyed, true);
        assert.equal(failure.telemetry.created, failure.telemetry.destroyed);
      }

      const wide = { width: 128, heads: 8, layers: 4 };
      await compare(await workload(wide, 0.00001, freshCampaignModel(101, campaignSchemaFor(wide))), trainerPath, engineVersion, 0);
    }, { timeoutMs: 230_000 });
  } finally {
    server.close();
  }
});
