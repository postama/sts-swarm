import assert from "node:assert/strict";
import { test } from "node:test";
import { gzipSync } from "node:zlib";
import { sha256 } from "./blobs.mjs";
import { encodeCampaignExperience } from "./campaign_experience.mjs";
import { campaignSchemaFor, decodeCampaignModel, freshCampaignModel } from "./campaign_model.mjs";
import { createSharedDictionary, materializeFrame, packFrame } from "./experience_inputs.mjs";
import { StrategicTrainer } from "./strategic_trainer.mjs";
import { sumTacticalGradients, tacticalShardGradient } from "./tactical_shards.mjs";
import { TacticalTrainer } from "./tactical_trainer.mjs";
import { defaultArch, makeRoundChunks } from "./train_worker_fixture.mjs";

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
    const [, result] = await Promise.all([
      workerHandler({ data: { model: model.slice(0), chunks, seed, manifest } }),
      done.promise,
    ]);
    return { result, progress };
  } finally {
    currentListener = null;
  }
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

  assert.equal(result.examples, 290);
  assert.equal(result.optimizer_steps, 57);
  assert.equal(result.strategic_examples, 32);
  assert.equal(result.strategic_optimizer_steps, 6);
  assert.equal(modelDigest, "ca429cbdabe9fc433eff449654b51ff538eb009c462d96d4de2779ece206f4a3");
  assert.equal(analyticsDigest, "7c9dc21fd78ce8e2d518dc09bdd399396b2a8bfea4a385b0923358c66d1d1237");
  assertLossClose(result.initial_loss, 1.8880952968101203, "Tactical initial loss");
  assertEpochLossesClose(result.epochs, [
    1.5201927624697396,
    1.4204866610009603,
    1.178993316525397,
  ], "Tactical");
  assertLossClose(result.strategic_initial_loss, 0.16191905280798038, "Strategic initial loss");
  assertEpochLossesClose(result.strategic_epochs, [
    0.036004906648926235,
    0.014917396691568333,
    -0.002265030169243669,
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

  assert.equal(trained3.result.examples, 891);
  assert.equal(trained3.result.optimizer_steps, 219);
  assert.equal(trained3.result.strategic_examples, 29);
  assert.equal(trained3.result.strategic_optimizer_steps, 15);
  assert.equal(modelDigest, "d5dafe1c01c94f90042f7db88de44abb5d5f7200893c9c12f96e269549246423");
  assert.equal(analyticsDigest, "4dab8ad4cb29a6ff1c33e0411e20a061c12d1a3217869b6360a645d9a8141d2d");
  assertLossClose(trained3.result.initial_loss, 1.4697928117131225, "Tactical initial loss");
  assertEpochLossesClose(trained3.result.epochs, [
    1.1308926741700358,
    1.0083787615792672,
    0.8966281705053154,
  ], "Tactical");
  assertLossClose(trained3.result.strategic_initial_loss, 3.9687166477841984e-05, "Strategic initial loss");
  assertEpochLossesClose(trained3.result.strategic_epochs, [
    -0.0069241156788029876,
    -0.00963702510523855,
    -0.010860746913469404,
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

test("packFrame + materializeFrame preserves tensor layouts and deduplicates dictionaries", async () => {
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
        const packed = packFrame(frame, resolve);
        const actual = materializeFrame(packed, shared.entries);
        assert.equal(actual.entity_fields.constructor, Float32Array);
        assert.equal(actual.entity_fields.length, actual.entities * 28);
        assert.equal(actual.entity_owners.constructor, Int32Array);
        assert.equal(actual.entity_owners.length, actual.entities);
        assert.equal(actual.actor_entity_idx.constructor, Int32Array);
        assert.equal(actual.actor_entity_idx.length, actual.actors);
        assert.equal(actual.action_scalars.constructor, Float32Array);
        assert.equal(actual.action_scalars.length, actual.actions * 24);
        assert.equal(actual.actor_deltas.constructor, Float32Array);
        assert.equal(actual.actor_deltas.length, actual.actions * actual.actors * 22);
        assert.deepEqual(actual.entity_fields, Float32Array.from(frame[0].flatMap(([fields]) => fields)));
        assert.deepEqual(actual.actor_entity_idx, Int32Array.from(frame[1]));
        assert.deepEqual(actual.action_scalars, Float32Array.from(frame[2].flatMap(([scalars]) => scalars)));
        assert.deepEqual(actual.joinOffsets, packed.joinOffsets);
        assert.deepEqual(actual.joinIndices, packed.joinIndices);
        assert.deepEqual(actual.joinValues, packed.joinValues);
        checkedFrames++;
      }
    }
  }
  const sealed = shared.seal();
  assert(checkedFrames > 0);
  assert(sealed.length < totalRawDictEntries, `expected deduplicated dictionary (${sealed.length} < ${totalRawDictEntries})`);
});

test("Tactical shards reduce before one Adam step with fixed partition order", async (t) => {
  const model = freshCampaignModel(602, defaultSchema);
  const { chunks: [{ raw }] } = await makeRoundChunks({
    seriesId: "parity-shards", round: 1, rounds: 1, startSeed: 602, count: 1, modelBytes: model,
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

test("shared Tactical assembly enforces live replay-window and target checks", async () => {
  const { assembleCampaignExamples } = await import("./train_worker.mjs");
  const model = freshCampaignModel(711, defaultSchema);
  const { manifest, chunks } = await makeRoundChunks({
    seriesId: "shared-assembly", round: 1, rounds: 1, startSeed: 711, count: 2, modelBytes: model,
  });
  const trainer = new StrategicTrainer(defaultSchema.strategic, decodeCampaignModel(model, defaultSchema).strategic.weights);
  const copy = () => chunks.map(({ bytes, manifest: m, result }) => ({ bytes: bytes.slice(), manifest: m, result }));
  const assembled = await assembleCampaignExamples(copy(), manifest, defaultSchema, trainer);
  assert(assembled.tactical.length > 0);
  const tacticalOnly = await assembleCampaignExamples(copy(), manifest, defaultSchema);
  assert.equal(tacticalOnly.strategic.length, 0);
  assert.equal(tacticalOnly.tactical.length, assembled.tactical.length);
  await assert.rejects(assembleCampaignExamples([copy()[0], copy()[0]], manifest, defaultSchema, trainer),
    /outside its replay window/);
  await assert.rejects(assembleCampaignExamples(copy().slice(0, 1), manifest, defaultSchema, trainer),
    /Missing current-round campaign experience/);
  await assert.rejects(assembleCampaignExamples(copy(), { ...manifest, phase: "eval" }, defaultSchema),
    /Training requires train-phase experience/);
  const evalChunk = copy();
  evalChunk[0].manifest = { ...evalChunk[0].manifest, phase: "eval" };
  await assert.rejects(assembleCampaignExamples(evalChunk, manifest, defaultSchema),
    /Training requires train-phase experience/);

  const bad = copy();
  const record = JSON.parse(chunks[0].raw);
  record[3][0].value = [2, 0.5];
  const gz = gzipSync(Buffer.from(JSON.stringify(record), "utf8")).toString("base64");
  bad[0].bytes = encodeCampaignExperience(bad[0].manifest, bad[0].result.chunk_index, gz);
  await assert.rejects(assembleCampaignExamples(bad, manifest, defaultSchema, trainer), /Invalid campaign combat target/);
});

test("complete and update-only Tactical schedules apply identical minibatches and Adam state", async () => {
  const { assembleCampaignExamples, fitTacticalSchedule } = await import("./train_worker.mjs");
  const model = freshCampaignModel(712, defaultSchema);
  const { manifest, chunks } = await makeRoundChunks({
    seriesId: "shared-schedule", round: 1, rounds: 1, startSeed: 712, count: 1, modelBytes: model,
  });
  const trainerS = new StrategicTrainer(defaultSchema.strategic, decodeCampaignModel(model, defaultSchema).strategic.weights);
  const examples = (await assembleCampaignExamples(chunks.map(({ bytes, manifest: m, result }) => ({
    bytes: bytes.slice(), manifest: m, result,
  })), manifest, defaultSchema, trainerS)).tactical;
  const tactical = decodeCampaignModel(model, defaultSchema).tactical;
  const makeTrainer = () => new TacticalTrainer(defaultSchema, tactical.weights.slice(), structuredClone(tactical.optimizer), manifest.learning_rate);
  const complete = makeTrainer();
  const updateOnly = makeTrainer();
  const a = await fitTacticalSchedule(complete, examples, manifest.start_seed);
  const b = await fitTacticalSchedule(updateOnly, examples, manifest.start_seed, {
    diagnostics: false,
    updateBatch(trainer, data, batch) {
      trainer.accumulate(data, batch);
      trainer.step(1 / batch.length);
    },
  });
  assert.equal(a.updates, b.updates);
  assert.equal(a.frames, b.frames);
  assert.deepEqual(updateOnly.weights, complete.weights);
  assert.deepEqual(updateOnly.optimizer, complete.optimizer);
  assert.equal(a.checkpoint.optimizer.step, b.checkpoint.optimizer.step);

  const bounded = makeTrainer();
  const limited = await fitTacticalSchedule(bounded, examples, manifest.start_seed, {
    updates: 2, diagnostics: false,
  });
  assert.equal(limited.updates, 2);
  assert.equal(limited.frames, 32);
  assert.equal(bounded.optimizer.step, tactical.optimizer.step + 2);
});

test("live Tactical worker selects CPU fallback and reports hardware WebGPU setup failures", async (t) => {
  const architecture = { width: 8, heads: 1, layers: 1 };
  const model = freshCampaignModel(101, campaignSchemaFor(architecture));
  const { manifest, chunks: [chunk] } = await makeRoundChunks({
    seriesId: "adapter-selection", round: 1, rounds: 1, startSeed: 101,
    count: 1, modelBytes: model, architecture, character: "ironclad",
  });
  const train = () => runTrainWorker({ model, manifest, seed: manifest.start_seed, chunks: [chunk] });
  const cpu = await train();
  assert.ok(cpu.result.optimizer_steps > 0);

  for (const [label, gpu] of [
    ["missing navigator.gpu", undefined],
    ["no adapter", { requestAdapter: async () => null }],
    ["adapter request rejected", { requestAdapter: async () => { throw new Error("adapter unavailable"); } }],
    ...[true, undefined, null, 0].map((isFallbackAdapter) => [
      `adapter hardware flag ${isFallbackAdapter}`,
      { requestAdapter: async () => ({
        info: { isFallbackAdapter },
        requestDevice: () => assert.fail("Unverified hardware must not open a device"),
      }) },
    ]),
  ]) {
    await t.test(label, async (subtest) => {
      subtest.mock.getter(globalThis, "navigator", () => ({ gpu }));
      const fallback = await train();
      assert.deepEqual(fallback.result.bytes, cpu.result.bytes);
      assert.deepEqual(fallback.result.analyticsBytes, cpu.result.analyticsBytes);
      assert.deepEqual(fallback.progress, cpu.progress);
    });
  }

  function mockHardware(subtest, requestDevice) {
    const requestAdapter = async () => ({
      info: { isFallbackAdapter: false },
      limits: { maxBufferSize: 256, maxStorageBufferBindingSize: 256 },
      requestDevice,
    });
    subtest.mock.getter(globalThis, "navigator", () => ({ gpu: { requestAdapter } }));
  }

  await t.test("hardware device request failure is reported", async (subtest) => {
    const requestDevice = subtest.mock.fn(async () => { throw new Error("device unavailable"); });
    mockHardware(subtest, requestDevice);
    await assert.rejects(train(), /Tactical WebGPU setup failed: device unavailable/);
    assert.equal(requestDevice.mock.callCount(), 1);
  });

  await t.test("shader load failure is reported and destroys the opened device", async (subtest) => {
    const lost = Promise.withResolvers();
    const destroy = subtest.mock.fn(() => lost.resolve({ message: "destroyed" }));
    mockHardware(subtest, async () => Object.assign(new EventTarget(), { destroy, lost: lost.promise }));
    subtest.mock.method(globalThis, "fetch", async () => new Response(null, { status: 404 }));
    await assert.rejects(train(), /Tactical WebGPU setup failed: Could not load the Tactical WebGPU shader/);
    assert.equal(destroy.mock.callCount(), 1);
  });
});
