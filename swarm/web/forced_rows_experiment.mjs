import assert from "node:assert/strict";
import { execFileSync } from "node:child_process";
import { readFile, writeFile } from "node:fs/promises";
import { arch, cpus, platform, totalmem } from "node:os";
import { parseArgs } from "node:util";
import { Worker, isMainThread, parentPort } from "node:worker_threads";
import { gzipSync } from "node:zlib";
import { sha256 } from "./blobs.mjs";
import { encodeCampaignExperience, readCampaignExperience, validActionIndex } from "./campaign_experience.mjs";
import { campaignSchemaFor, decodeCampaignModel, freshCampaignModel } from "./campaign_model.mjs";
import { createSharedDictionary, materializeFrame, numbers, packFrame } from "./experience_inputs.mjs";
import initWasm, { playback_campaign, run_campaign, warmup_catalog } from "./rust_wasm/spire_wasm.js";
import { exampleAt, shuffledIndices, TacticalTrainer } from "./tactical_trainer.mjs";

if (!isMainThread) {
  const wasmBytes = await readFile(new URL("./rust_wasm/spire_wasm_bg.wasm", import.meta.url));
  await initWasm({ module_or_path: wasmBytes });
  warmup_catalog();
  parentPort.on("message", async ({ id, index, manifest, opts, modelU8 }) => {
    const { raw, summary } = JSON.parse(run_campaign(JSON.stringify(opts), modelU8));
    const gzBase64 = gzipSync(Buffer.from(raw, "utf8")).toString("base64");
    const bytes = encodeCampaignExperience(manifest, index, gzBase64);
    const episode = await readCampaignExperience(bytes, manifest, { chunk_index: index, summary });
    const strategicIndices = episode.summary.truncated
      ? episode.strategic
      : episode.strategic.map((row) => row[1]);
    const combatIndexLists = episode.tactical.map(
      (combat) => combat.selected ?? combat.frames.map((row) => row[2]),
    );
    const trace = JSON.parse(
      playback_campaign(
        BigInt(opts.seed),
        opts.character,
        opts.ascension,
        JSON.stringify([strategicIndices, combatIndexLists, episode.summary, episode.diagnostics]),
      ),
    );
    parentPort.postMessage({ id, summary, episode, trace });
  });
} else {
const { values } = parseArgs({
  options: {
    "train-runs": { type: "string", default: "48" },
    "eval-runs": { type: "string", default: "48" },
    "train-seed": { type: "string", default: "1001" },
    "eval-seed": { type: "string", default: "2001" },
    "model-seed": { type: "string", default: "101" },
    checkpoint: { type: "string" },
    "checkpoint-meta": { type: "string" },
    "train-shuffle-seed": { type: "string", default: "1001" },
    simulations: { type: "string", default: "4" },
    width: { type: "string", default: "16" },
    heads: { type: "string", default: "2" },
    layers: { type: "string", default: "1" },
    ascension: { type: "string", default: "0" },
    character: { type: "string", default: "all" },
    "learning-rate": { type: "string", default: "0.003" },
    "batch-size": { type: "string", default: "16" },
    epochs: { type: "string", default: "3" },
    repetitions: { type: "string", default: "3" },
    "bootstrap-samples": { type: "string", default: "2000" },
    workers: { type: "string", default: "1" },
    output: { type: "string" },
  },
});

const config = {
  trainRuns: Number(values["train-runs"]),
  evalRuns: Number(values["eval-runs"]),
  trainSeed: Number(values["train-seed"]),
  evalSeed: Number(values["eval-seed"]),
  modelSeed: Number(values["model-seed"]),
  checkpoint: values.checkpoint ?? null,
  checkpointMeta: values["checkpoint-meta"] ?? null,
  trainShuffleSeed: Number(values["train-shuffle-seed"]),
  simulations: Number(values.simulations),
  width: Number(values.width),
  heads: Number(values.heads),
  layers: Number(values.layers),
  ascension: Number(values.ascension),
  character: values.character,
  learningRate: Number(values["learning-rate"]),
  batchSize: Number(values["batch-size"]),
  epochs: Number(values.epochs),
  repetitions: Number(values.repetitions),
  bootstrapSamples: Number(values["bootstrap-samples"]),
  workers: Number(values.workers),
};

assert(Number.isInteger(config.trainRuns) && config.trainRuns >= 1, "--train-runs must be >= 1");
assert(Number.isInteger(config.evalRuns) && config.evalRuns >= 1, "--eval-runs must be >= 1");
assert(Number.isInteger(config.trainSeed) && config.trainSeed >= 0, "--train-seed must be >= 0");
assert(Number.isInteger(config.evalSeed) && config.evalSeed >= 0, "--eval-seed must be >= 0");
assert(
  config.trainSeed + config.trainRuns <= config.evalSeed || config.evalSeed + config.evalRuns <= config.trainSeed,
  "Training and held-out campaign seed ranges must be disjoint",
);
assert(Number.isInteger(config.simulations) && config.simulations >= 1, "--simulations must be >= 1");
assert(Number.isInteger(config.batchSize) && config.batchSize >= 1, "--batch-size must be >= 1");
assert(Number.isInteger(config.epochs) && config.epochs >= 1, "--epochs must be >= 1");
assert(Number.isInteger(config.repetitions) && config.repetitions >= 1, "--repetitions must be >= 1");
assert(Number.isInteger(config.bootstrapSamples) && config.bootstrapSamples >= 100, "--bootstrap-samples must be >= 100");
assert(Number.isInteger(config.workers) && config.workers >= 1, "--workers must be >= 1");

const round = (value, digits = 6) => Number(value.toFixed(digits));

function rangesDisjoint([aStart, aEnd], [bStart, bEnd]) {
  return aEnd < bStart || bEnd < aStart;
}

function median(valuesList) {
  const sorted = [...valuesList].sort((a, b) => a - b);
  const mid = Math.floor(sorted.length / 2);
  return sorted.length % 2 === 1 ? sorted[mid] : (sorted[mid - 1] + sorted[mid]) / 2;
}

function summarizeTimings(samples) {
  return {
    medianMs: round(median(samples), 2),
    minMs: round(Math.min(...samples), 2),
    maxMs: round(Math.max(...samples), 2),
    samplesMs: samples.map((v) => round(v, 2)),
  };
}

function summarizeArrayStats(arr) {
  let nonZero = 0;
  let maxAbs = 0;
  let sumSq = 0;
  let minVal = Infinity;
  let maxVal = -Infinity;
  for (let i = 0; i < arr.length; i++) {
    const v = arr[i];
    if (v !== 0) nonZero++;
    const abs = Math.abs(v);
    if (abs > maxAbs) maxAbs = abs;
    sumSq += v * v;
    if (v < minVal) minVal = v;
    if (v > maxVal) maxVal = v;
  }
  return {
    length: arr.length,
    nonZero,
    nonZeroFraction: round(arr.length ? nonZero / arr.length : 0, 6),
    l2Norm: round(Math.sqrt(sumSq), 6),
    maxAbs: round(maxAbs, 6),
    min: round(minVal, 6),
    max: round(maxVal, 6),
  };
}

// Two-sided 95% Student-t critical values for small df, with Cornish-Fisher approximation for df > 30.
const T_CRIT_95 = [
  null,
  12.7062, 4.3027, 3.1824, 2.7764, 2.5706, 2.4469, 2.3646, 2.3060, 2.2622, 2.2281,
  2.2010, 2.1788, 2.1604, 2.1448, 2.1314, 2.1199, 2.1098, 2.1009, 2.0930, 2.0860,
  2.0796, 2.0739, 2.0687, 2.0639, 2.0595, 2.0555, 2.0518, 2.0484, 2.0452, 2.0423,
];

function tCrit95(df) {
  if (df <= 0) return null;
  if (df < T_CRIT_95.length) return T_CRIT_95[df];
  const z = 1.959964;
  return z + (z ** 3 + z) / (4 * df) + (5 * z ** 5 + 16 * z ** 3 + 3 * z) / (96 * df * df);
}

function mulberry32(seed) {
  let a = seed >>> 0;
  return () => {
    a = (a + 0x6d2b79f5) >>> 0;
    let t = Math.imul(a ^ (a >>> 15), 1 | a);
    t = (t + Math.imul(t ^ (t >>> 7), 61 | t)) ^ t;
    return ((t ^ (t >>> 14)) >>> 0) / 4294967296;
  };
}

function packTacticalExample([frame, policy, selected], value, resolveToken, combatId, campaignSeed, act) {
  if (!validActionIndex(selected, frame)) throw new Error("Invalid Tactical action index");
  const legalActions = frame[2].length;
  if (
    policy.length !== legalActions ||
    !policy.every((p) => Number.isFinite(p) && p >= 0 && p <= 1) ||
    Math.abs(policy.reduce((sum, p) => sum + p, 0) - 1) >= 1e-6
  ) {
    throw new Error("Invalid Tactical visit policy");
  }
  const [win, hp] = numbers(value, 2);
  if (![0, 1].includes(win) || hp < 0 || hp > 1) {
    throw new Error("Invalid campaign combat target");
  }
  return {
    packed: packFrame(frame, resolveToken),
    label: Float32Array.from([...policy, win, hp]),
    legalActions,
    isForced: legalActions === 1,
    win,
    hp,
    combatId,
    campaignSeed,
    act,
  };
}

function makeDataset(refs, dictionaryEntries) {
  return {
    length: refs.length,
    refs,
    get(index) {
      const { packed, label } = refs[index];
      return {
        inputs: materializeFrame(packed, dictionaryEntries),
        labels: [label],
      };
    },
  };
}

function cloneTacticalCheckpoint(tactical) {
  return {
    weights: new Float32Array(tactical.weights),
    optimizer: {
      step: tactical.optimizer.step,
      first: new Float32Array(tactical.optimizer.first),
      second: new Float32Array(tactical.optimizer.second),
    },
  };
}

function makeActStatsAccumulator() {
  return {
    campaigns: new Set(),
    completedCombats: 0,
    combatWins: 0,
    forcedRows: 0,
    multiActionRows: 0,
    totalRows: 0,
    combatsWithForcedRows: new Set(),
    combatsWithMultiActionRows: new Set(),
  };
}

function finalizeActStats(acc) {
  return {
    campaigns: acc.campaigns.size,
    completedCombats: acc.completedCombats,
    combatWins: acc.combatWins,
    forcedRows: acc.forcedRows,
    multiActionRows: acc.multiActionRows,
    totalRows: acc.totalRows,
    forcedShare: round(acc.totalRows ? acc.forcedRows / acc.totalRows : 0, 4),
    combatsWithForcedRows: acc.combatsWithForcedRows.size,
    combatsWithMultiActionRows: acc.combatsWithMultiActionRows.size,
  };
}

function actBucketKey(act) {
  return `act_${act}`;
}

async function generateSplit(name, startSeed, runCount, schema, modelU8, modelRevision) {
  const dict = createSharedDictionary(schema);
  const refs = [];
  const manifest = {
    id: `m8-${name}:${startSeed}`,
    series_id: `m8-forced-rows`,
    round: 1,
    rounds: 1,
    phase: "train",
    workload: "campaign_self_play",
    chunk_size: 1,
    chunk_count: runCount,
    start_seed: startSeed,
    ascension: config.ascension,
    character: config.character,
    simulations: config.simulations,
    width: config.width,
    heads: config.heads,
    layers: config.layers,
    learning_rate: config.learningRate,
    tactical_replay_rounds: 3,
    strategic_replay_rounds: 1,
    model_revision: modelRevision,
  };

  const stats = {
    name,
    startSeed,
    endSeed: startSeed + runCount - 1,
    episodes: runCount,
    wins: 0,
    losses: 0,
    truncated: 0,
    campaignsReachedActII: 0,
    campaignsReachedActIII: 0,
    totalFloors: 0,
    completedCombats: 0,
    completedCombatsFromTruncated: 0,
    combatWins: 0,
    forcedRows: 0,
    multiActionRows: 0,
    totalRows: 0,
    diagnostics: {
      trained_forced: 0,
      trained_search: 0,
      trained_belief_fallback: 0,
      unfinished_forced: 0,
      unfinished_search: 0,
      unfinished_belief_fallback: 0,
      handoff: 0,
      repeated_states: 0,
    },
  };

  const byActAcc = {
    act_1: makeActStatsAccumulator(),
    act_2: makeActStatsAccumulator(),
    act_3: makeActStatsAccumulator(),
    beyond_act_1: makeActStatsAccumulator(),
  };

  const forcedCombats = new Set();
  const multiActionCombats = new Set();
  const allCombats = new Set();
  let nextCombatId = 0;

  const genStart = performance.now();
  let rolled;
  if (config.workers > 1) {
    const pool = Array.from({ length: config.workers }, () => new Worker(new URL(import.meta.url)));
    try {
      rolled = await new Promise((resolveAll, rejectAll) => {
        const results = new Array(runCount);
        let nextIdx = 0;
        let doneCount = 0;
        const dispatch = (worker) => {
          if (nextIdx >= runCount) return;
          const idx = nextIdx++;
          const onMsg = (msg) => {
            worker.off("message", onMsg);
            worker.off("error", onErr);
            results[idx] = msg;
            if (++doneCount === runCount) resolveAll(results);
            else dispatch(worker);
          };
          const onErr = (err) => {
            worker.off("message", onMsg);
            rejectAll(err);
          };
          worker.on("message", onMsg);
          worker.on("error", onErr);
          worker.postMessage({
            id: idx,
            index: idx,
            manifest,
            opts: {
              seed: startSeed + idx,
              simulations: config.simulations,
              ascension: config.ascension,
              evaluation: false,
              character: config.character,
              width: config.width,
              heads: config.heads,
              layers: config.layers,
            },
            modelU8,
          });
        };
        for (const w of pool) dispatch(w);
      });
    } finally {
      for (const w of pool) await w.terminate();
    }
  } else {
    rolled = [];
    for (let index = 0; index < runCount; index++) {
      const seed = startSeed + index;
      const { raw, summary } = JSON.parse(
        run_campaign(
          JSON.stringify({
            seed,
            simulations: config.simulations,
            ascension: config.ascension,
            evaluation: false,
            character: config.character,
            width: config.width,
            heads: config.heads,
            layers: config.layers,
          }),
          modelU8,
        ),
      );
      const gzBase64 = gzipSync(Buffer.from(raw, "utf8")).toString("base64");
      const bytes = encodeCampaignExperience(manifest, index, gzBase64);
      const episode = await readCampaignExperience(bytes, manifest, { chunk_index: index, summary });
      const strategicIndices = episode.summary.truncated
        ? episode.strategic
        : episode.strategic.map((row) => row[1]);
      const combatIndexLists = episode.tactical.map(
        (combat) => combat.selected ?? combat.frames.map((row) => row[2]),
      );
      const trace = JSON.parse(
        playback_campaign(
          BigInt(seed),
          config.character,
          config.ascension,
          JSON.stringify([strategicIndices, combatIndexLists, episode.summary, episode.diagnostics]),
        ),
      );
      rolled.push({ summary, episode, trace });
    }
  }

  for (let index = 0; index < runCount; index++) {
    const seed = startSeed + index;
    const { summary, episode, trace } = rolled[index];
    assert(!trace.error, `Seed ${seed}: verified replay failed: ${trace.error}`);
    assert.equal(trace.verification, "recorded_actions", `Seed ${seed}: unexpected replay verification mode`);
    const combatFloors = trace.floors.filter((f) => f.combat !== null);
    assert.equal(
      combatFloors.length,
      episode.tactical.length,
      `Seed ${seed}: replay combat floor count (${combatFloors.length}) != tactical combat count (${episode.tactical.length})`,
    );

    stats.wins += summary.wins;
    stats.losses += summary.losses;
    stats.truncated += summary.truncated;
    stats.campaignsReachedActII += summary.act_ii;
    stats.campaignsReachedActIII += summary.act_iii;
    stats.totalFloors += summary.total_floors;
    stats.completedCombats += summary.combats;
    if (summary.truncated) stats.completedCombatsFromTruncated += summary.combats;
    stats.combatWins += summary.combat_wins;

    const td = episode.diagnostics.tactical;
    for (const key of Object.keys(stats.diagnostics)) {
      stats.diagnostics[key] += td[key];
    }

    const resolveTactical = dict.forEpisode(episode.dictionary);
    let epForced = 0;
    let epMulti = 0;
    const completedTactical = episode.tactical.slice(0, summary.combats);
    for (let cIdx = 0; cIdx < completedTactical.length; cIdx++) {
      const { value, frames } = completedTactical[cIdx];
      const floor = combatFloors[cIdx];
      const act = floor.act;
      assert(Number.isInteger(act) && act >= 1 && act <= 4, `Seed ${seed}: invalid combat act ${act}`);
      const expectedOutcome = value[0] === 1 ? "won" : "lost";
      assert.equal(
        floor.combat.outcome,
        expectedOutcome,
        `Seed ${seed} combat ${cIdx}: replay outcome (${floor.combat.outcome}) != tactical target (${expectedOutcome})`,
      );

      const combatId = nextCombatId++;
      const actKey = actBucketKey(act);
      if (!byActAcc[actKey]) byActAcc[actKey] = makeActStatsAccumulator();
      const targetBuckets = act >= 2 ? [byActAcc[actKey], byActAcc.beyond_act_1] : [byActAcc[actKey]];
      for (const b of targetBuckets) {
        b.campaigns.add(seed);
        b.completedCombats++;
        if (value[0] === 1) b.combatWins++;
      }

      for (const frame of frames) {
        const ref = packTacticalExample(frame, value, resolveTactical, combatId, seed, act);
        refs.push(ref);
        allCombats.add(combatId);
        if (ref.isForced) {
          epForced++;
          forcedCombats.add(combatId);
          for (const b of targetBuckets) {
            b.forcedRows++;
            b.totalRows++;
            b.combatsWithForcedRows.add(combatId);
          }
        } else {
          epMulti++;
          multiActionCombats.add(combatId);
          for (const b of targetBuckets) {
            b.multiActionRows++;
            b.totalRows++;
            b.combatsWithMultiActionRows.add(combatId);
          }
        }
      }
    }

    assert.equal(
      epForced,
      td.trained_forced,
      `Seed ${seed}: forced row count (${epForced}) != diagnostics.tactical.trained_forced (${td.trained_forced})`,
    );
    assert.equal(
      epMulti,
      td.trained_search + td.trained_belief_fallback,
      `Seed ${seed}: multi-action row count (${epMulti}) != trained_search + trained_belief_fallback (${td.trained_search + td.trained_belief_fallback})`,
    );

    stats.forcedRows += epForced;
    stats.multiActionRows += epMulti;
    stats.totalRows += epForced + epMulti;
  }

  const generationMs = round(performance.now() - genStart, 2);
  const dictionaryEntries = dict.seal();

  const trainedDiagnosticsTotal =
    stats.diagnostics.trained_forced +
    stats.diagnostics.trained_search +
    stats.diagnostics.trained_belief_fallback;
  const unfinishedMultiAction =
    stats.diagnostics.unfinished_search + stats.diagnostics.unfinished_belief_fallback;
  const unfinishedTotal = stats.diagnostics.unfinished_forced + unfinishedMultiAction;

  assert.equal(stats.forcedRows, stats.diagnostics.trained_forced);
  assert.equal(
    stats.multiActionRows,
    stats.diagnostics.trained_search + stats.diagnostics.trained_belief_fallback,
  );
  assert.equal(stats.totalRows, trainedDiagnosticsTotal);

  const byAct = Object.fromEntries(
    Object.entries(byActAcc).map(([key, acc]) => [key, finalizeActStats(acc)]),
  );
  assert.equal(
    byAct.act_1.totalRows + byAct.beyond_act_1.totalRows,
    stats.totalRows,
    `${name}: Act I + Beyond Act I row counts do not sum to totalRows`,
  );

  return {
    refs,
    dictionaryEntries,
    stats: {
      ...stats,
      meanFloors: round(stats.totalFloors / runCount, 3),
      forcedShare: round(stats.totalRows ? stats.forcedRows / stats.totalRows : 0, 4),
      combatsWithForcedRows: forcedCombats.size,
      combatsWithMultiActionRows: multiActionCombats.size,
      combatsWithAnyRows: allCombats.size,
      byAct,
      reconciled: {
        forcedMatchesTrainedForced: stats.forcedRows === stats.diagnostics.trained_forced,
        multiMatchesTrainedSearchPlusFallback:
          stats.multiActionRows === stats.diagnostics.trained_search + stats.diagnostics.trained_belief_fallback,
        totalMatchesTrainedDiagnostics: stats.totalRows === trainedDiagnosticsTotal,
        actsSumToTotal: byAct.act_1.totalRows + byAct.beyond_act_1.totalRows === stats.totalRows,
      },
      unfinished: {
        forced: stats.diagnostics.unfinished_forced,
        multiAction: unfinishedMultiAction,
        search: stats.diagnostics.unfinished_search,
        beliefFallback: stats.diagnostics.unfinished_belief_fallback,
        total: unfinishedTotal,
      },
      generationMs,
    },
  };
}

function makeScoreBucket() {
  return {
    rows: 0,
    combats: new Set(),
    campaigns: new Set(),
    winSqErr: 0,
    hpAbsErr: 0,
    predWinSum: 0,
    targetWinSum: 0,
    predHpSum: 0,
    targetHpSum: 0,
    byCampaign: new Map(),
  };
}

function addToScoreBucket(bucket, ref, predWin, predHp, winErr, hpErr) {
  bucket.rows++;
  bucket.combats.add(ref.combatId);
  bucket.campaigns.add(ref.campaignSeed);
  const wSq = winErr * winErr;
  bucket.winSqErr += wSq;
  bucket.hpAbsErr += hpErr;
  bucket.predWinSum += predWin;
  bucket.targetWinSum += ref.win;
  bucket.predHpSum += predHp;
  bucket.targetHpSum += ref.hp;

  let c = bucket.byCampaign.get(ref.campaignSeed);
  if (!c) {
    c = { rows: 0, winSqErr: 0, hpAbsErr: 0 };
    bucket.byCampaign.set(ref.campaignSeed, c);
  }
  c.rows++;
  c.winSqErr += wSq;
  c.hpAbsErr += hpErr;
}

function summarizeScoreBucket(g) {
  return {
    rows: g.rows,
    combats: g.combats.size,
    campaigns: g.campaigns.size,
    winBrier: g.rows ? round(g.winSqErr / g.rows, 6) : null,
    hpMae: g.rows ? round(g.hpAbsErr / g.rows, 6) : null,
    meanPredWin: g.rows ? round(g.predWinSum / g.rows, 6) : null,
    meanTargetWin: g.rows ? round(g.targetWinSum / g.rows, 6) : null,
    meanPredHp: g.rows ? round(g.predHpSum / g.rows, 6) : null,
    meanTargetHp: g.rows ? round(g.targetHpSum / g.rows, 6) : null,
  };
}

const ACT_STRATA = ["act_1", "act_2", "act_3", "beyond_act_1"];
const ACTION_STRATA = ["forced", "multi_action", "all"];

function scoreHeldOut(trainer, evalDataset) {
  const overall = {
    forced: makeScoreBucket(),
    multi_action: makeScoreBucket(),
    all: makeScoreBucket(),
  };
  const byAct = Object.fromEntries(
    ACT_STRATA.map((actKey) => [
      actKey,
      {
        forced: makeScoreBucket(),
        multi_action: makeScoreBucket(),
        all: makeScoreBucket(),
      },
    ]),
  );

  for (let i = 0; i < evalDataset.length; i++) {
    const ref = evalDataset.refs[i];
    const { inputs } = evalDataset.get(i);
    const { predictions } = trainer.forward(inputs);
    const [predWin, predHp] = predictions[0].value;
    const winErr = predWin - ref.win;
    const hpErr = Math.abs(predHp - ref.hp);

    const actionKey = ref.isForced ? "forced" : "multi_action";
    addToScoreBucket(overall.all, ref, predWin, predHp, winErr, hpErr);
    addToScoreBucket(overall[actionKey], ref, predWin, predHp, winErr, hpErr);

    const actKey = actBucketKey(ref.act);
    if (byAct[actKey]) {
      addToScoreBucket(byAct[actKey].all, ref, predWin, predHp, winErr, hpErr);
      addToScoreBucket(byAct[actKey][actionKey], ref, predWin, predHp, winErr, hpErr);
    }
    if (ref.act >= 2) {
      addToScoreBucket(byAct.beyond_act_1.all, ref, predWin, predHp, winErr, hpErr);
      addToScoreBucket(byAct.beyond_act_1[actionKey], ref, predWin, predHp, winErr, hpErr);
    }
  }

  const summary = {
    forced: summarizeScoreBucket(overall.forced),
    multi_action: summarizeScoreBucket(overall.multi_action),
    all: summarizeScoreBucket(overall.all),
    byAct: Object.fromEntries(
      ACT_STRATA.map((actKey) => [
        actKey,
        {
          forced: summarizeScoreBucket(byAct[actKey].forced),
          multi_action: summarizeScoreBucket(byAct[actKey].multi_action),
          all: summarizeScoreBucket(byAct[actKey].all),
        },
      ]),
    ),
  };

  return { summary, rawBuckets: { overall, byAct } };
}

function computePairedUncertainty(bucketMulti, bucketAll, metricField, bootstrapSeed) {
  const seeds = [...bucketAll.byCampaign.keys()].sort((a, b) => a - b);
  const n = seeds.length;
  const totalRows = bucketAll.rows;
  assert.equal(totalRows, bucketMulti.rows, "Paired comparison row counts must match");

  if (totalRows === 0) {
    return {
      rows: 0,
      campaigns: 0,
      rowWeightedDiff: null,
      insufficientCoverage: true,
    };
  }

  const rowWeightedMulti = bucketMulti[metricField] / totalRows;
  const rowWeightedAll = bucketAll[metricField] / totalRows;
  const rowWeightedDiff = rowWeightedMulti - rowWeightedAll;

  if (n < 2) {
    return {
      rows: totalRows,
      campaigns: n,
      rowWeightedDiff: round(rowWeightedDiff, 6),
      insufficientCoverage: true,
      campaignPairedMeanDiff: round(rowWeightedDiff, 6),
      campaignPairedSe: null,
      campaignPairedCi95: null,
      clusterBootstrapSe: null,
      clusterBootstrapCi95: null,
      improvedCampaigns: rowWeightedDiff < 0 ? 1 : 0,
      worsenedCampaigns: rowWeightedDiff > 0 ? 1 : 0,
      tiedCampaigns: rowWeightedDiff === 0 ? 1 : 0,
    };
  }

  const perCampaign = seeds.map((seed) => {
    const m = bucketMulti.byCampaign.get(seed);
    const a = bucketAll.byCampaign.get(seed);
    assert.equal(m.rows, a.rows, `Campaign ${seed} row mismatch in paired comparison`);
    return {
      rows: a.rows,
      multiSum: m[metricField],
      allSum: a[metricField],
      diffMean: m[metricField] / m.rows - a[metricField] / a.rows,
    };
  });

  const diffs = perCampaign.map((c) => c.diffMean);
  const meanDiff = diffs.reduce((s, d) => s + d, 0) / n;
  const variance = diffs.reduce((s, d) => s + (d - meanDiff) ** 2, 0) / (n - 1);
  const se = Math.sqrt(variance / n);
  const t = tCrit95(n - 1);
  const improved = diffs.filter((d) => d < -1e-12).length;
  const worsened = diffs.filter((d) => d > 1e-12).length;
  const tied = n - improved - worsened;

  // Deterministic campaign-cluster bootstrap for the row-weighted difference.
  const rng = mulberry32(bootstrapSeed);
  const bootDiffs = new Array(config.bootstrapSamples);
  for (let b = 0; b < config.bootstrapSamples; b++) {
    let sumMulti = 0;
    let sumAll = 0;
    let sumRows = 0;
    for (let k = 0; k < n; k++) {
      const idx = Math.floor(rng() * n);
      const c = perCampaign[idx];
      sumMulti += c.multiSum;
      sumAll += c.allSum;
      sumRows += c.rows;
    }
    bootDiffs[b] = (sumMulti - sumAll) / sumRows;
  }
  bootDiffs.sort((a, b) => a - b);
  const bootMean = bootDiffs.reduce((s, v) => s + v, 0) / bootDiffs.length;
  const bootSe = Math.sqrt(
    bootDiffs.reduce((s, v) => s + (v - bootMean) ** 2, 0) / (bootDiffs.length - 1),
  );
  const loIdx = Math.floor(0.025 * (bootDiffs.length - 1));
  const hiIdx = Math.ceil(0.975 * (bootDiffs.length - 1));

  return {
    rows: totalRows,
    campaigns: n,
    rowWeightedDiff: round(rowWeightedDiff, 6),
    insufficientCoverage: false,
    campaignPairedMeanDiff: round(meanDiff, 6),
    campaignPairedSe: round(se, 6),
    campaignPairedCi95: [round(meanDiff - t * se, 6), round(meanDiff + t * se, 6)],
    clusterBootstrapSe: round(bootSe, 6),
    clusterBootstrapCi95: [round(bootDiffs[loIdx], 6), round(bootDiffs[hiIdx], 6)],
    improvedCampaigns: improved,
    worsenedCampaigns: worsened,
    tiedCampaigns: tied,
  };
}

function compareEndpointPaired(multiRaw, allRaw, seedBase) {
  let seedOffset = 0;
  const compareBucket = (bMulti, bAll) => ({
    winBrier: computePairedUncertainty(bMulti, bAll, "winSqErr", seedBase + ++seedOffset),
    hpMae: computePairedUncertainty(bMulti, bAll, "hpAbsErr", seedBase + ++seedOffset),
  });

  return {
    overall: Object.fromEntries(
      ACTION_STRATA.map((ak) => [ak, compareBucket(multiRaw.overall[ak], allRaw.overall[ak])]),
    ),
    byAct: Object.fromEntries(
      ACT_STRATA.map((actKey) => [
        actKey,
        Object.fromEntries(
          ACTION_STRATA.map((ak) => [ak, compareBucket(multiRaw.byAct[actKey][ak], allRaw.byAct[actKey][ak])]),
        ),
      ]),
    ),
  };
}

/**
 * Runs minibatch updates using the exact same epoch shuffling and gradient
 * accumulation rules as TacticalTrainer.prototype.epoch, stopping at
 * targetSteps and invoking onStep after each optimizer update.
 */
function runUpdatesToStepBudget(trainer, dataset, targetSteps, onStep) {
  let steps = 0;
  let rowsProcessed = 0;
  let fullMinibatches = 0;
  let partialMinibatches = 0;
  const partialSizes = [];
  let epoch = 0;

  while (steps < targetSteps) {
    epoch++;
    const order = shuffledIndices(dataset.length, config.trainShuffleSeed + epoch);
    for (let i = 0; i < order.length && steps < targetSteps; i += config.batchSize) {
      const end = Math.min(i + config.batchSize, order.length);
      const batchLen = end - i;
      for (let k = i; k < end; k++) {
        const { inputs, labels } = exampleAt(dataset, order[k]);
        trainer.forward(inputs, labels, true);
      }
      trainer.step(1 / batchLen);
      steps++;
      rowsProcessed += batchLen;
      if (batchLen === config.batchSize) {
        fullMinibatches++;
      } else {
        partialMinibatches++;
        partialSizes.push(batchLen);
      }
      if (onStep) {
        onStep({
          steps,
          rowsProcessed,
          fullMinibatches,
          partialMinibatches,
          partialSizes: [...partialSizes],
          effectiveEpochs: round(rowsProcessed / dataset.length, 4),
          optimizerStep: trainer.optimizer.step,
        });
      }
    }
  }

  return {
    steps,
    rowsProcessed,
    fullMinibatches,
    partialMinibatches,
    partialSizes,
    effectiveEpochs: round(rowsProcessed / dataset.length, 4),
    optimizerStep: trainer.optimizer.step,
  };
}

async function runScoredArm(armName, dataset, baseTactical, schema, evalDataset, checkpointSteps) {
  const cp = cloneTacticalCheckpoint(baseTactical);
  assert.equal(cp.optimizer.step, baseTactical.optimizer.step);
  const trainer = new TacticalTrainer(schema, cp.weights, cp.optimizer, config.learningRate);
  const maxSteps = Math.max(...Object.values(checkpointSteps));
  const stepToLabels = new Map();
  for (const [label, stepCount] of Object.entries(checkpointSteps)) {
    const list = stepToLabels.get(stepCount) ?? [];
    list.push(label);
    stepToLabels.set(stepCount, list);
  }

  const endpoints = {};
  const rawEndpoints = {};
  const finalAccounting = runUpdatesToStepBudget(trainer, dataset, maxSteps, (accounting) => {
    const labels = stepToLabels.get(accounting.steps);
    if (!labels) return;
    const scored = scoreHeldOut(trainer, evalDataset);
    for (const label of labels) {
      endpoints[label] = {
        accounting,
        heldOut: scored.summary,
      };
      rawEndpoints[label] = scored.rawBuckets;
    }
  });

  assert.equal(
    trainer.optimizer.step,
    baseTactical.optimizer.step + maxSteps,
    `${armName}: final optimizer step mismatch`,
  );

  const finalWeightsSha256 = await sha256(new Uint8Array(trainer.weights.buffer));
  return {
    armName,
    trainRows: dataset.length,
    finalAccounting,
    finalWeightsSha256,
    endpoints,
    rawEndpoints,
  };
}

async function runTimedArm(dataset, baseTactical, schema, threeEpochSteps, commonHighSteps, commonLowSteps) {
  const cp3 = cloneTacticalCheckpoint(baseTactical);
  const trainer3 = new TacticalTrainer(schema, cp3.weights, cp3.optimizer, config.learningRate);

  const diagStart0 = performance.now();
  const initialTrainLoss = trainer3.meanLoss(dataset);
  let diagnosticLossMs = performance.now() - diagStart0;

  let pureUpdate3EpochMs = 0;
  let pureUpdateCommonLowMs = 0;
  let steps = 0;
  const epochTrainLosses = [];

  for (let epoch = 1; epoch <= config.epochs; epoch++) {
    const order = shuffledIndices(dataset.length, config.trainShuffleSeed + epoch);
    const updStart = performance.now();
    for (let i = 0; i < order.length; i += config.batchSize) {
      const end = Math.min(i + config.batchSize, order.length);
      const batchLen = end - i;
      for (let k = i; k < end; k++) {
        const { inputs, labels } = exampleAt(dataset, order[k]);
        trainer3.forward(inputs, labels, true);
      }
      trainer3.step(1 / batchLen);
      steps++;
      if (steps === commonLowSteps) {
        pureUpdateCommonLowMs = pureUpdate3EpochMs + (performance.now() - updStart);
      }
    }
    pureUpdate3EpochMs += performance.now() - updStart;

    const diagStart = performance.now();
    epochTrainLosses.push(round(trainer3.meanLoss(dataset), 6));
    diagnosticLossMs += performance.now() - diagStart;
  }
  assert.equal(steps, threeEpochSteps);
  if (threeEpochSteps === commonLowSteps) {
    pureUpdateCommonLowMs = pureUpdate3EpochMs;
  }

  let pureUpdateCommonHighMs = pureUpdate3EpochMs;
  let epoch = config.epochs;
  if (commonHighSteps > steps) {
    const extraStart = performance.now();
    while (steps < commonHighSteps) {
      epoch++;
      const order = shuffledIndices(dataset.length, config.trainShuffleSeed + epoch);
      for (let i = 0; i < order.length && steps < commonHighSteps; i += config.batchSize) {
        const end = Math.min(i + config.batchSize, order.length);
        const batchLen = end - i;
        for (let k = i; k < end; k++) {
          const { inputs, labels } = exampleAt(dataset, order[k]);
          trainer3.forward(inputs, labels, true);
        }
        trainer3.step(1 / batchLen);
        steps++;
      }
    }
    pureUpdateCommonHighMs += performance.now() - extraStart;
  }
  assert.equal(steps, commonHighSteps);

  const finalWeightsSha256 = await sha256(new Uint8Array(trainer3.weights.buffer));
  return {
    pureUpdate3EpochMs,
    diagnosticLossMs,
    trainWorkerEquivalent3EpochMs: pureUpdate3EpochMs + diagnosticLossMs,
    pureUpdateCommonLowMs,
    pureUpdateCommonHighMs,
    initialTrainLoss: round(initialTrainLoss, 6),
    epochTrainLosses,
    finalWeightsSha256,
  };
}

// --- Main ---
if (config.workers === 1) {
  const wasmBytes = await readFile(new URL("./rust_wasm/spire_wasm_bg.wasm", import.meta.url));
  await initWasm({ module_or_path: wasmBytes });
  warmup_catalog();
}

const schema = campaignSchemaFor({ width: config.width, heads: config.heads, layers: config.layers });

let modelBytes;
let checkpointProvenance = null;
if (config.checkpoint) {
  const buf = await readFile(config.checkpoint);
  modelBytes = buf.buffer.slice(buf.byteOffset, buf.byteOffset + buf.byteLength);
  if (config.checkpointMeta) {
    checkpointProvenance = JSON.parse(await readFile(config.checkpointMeta, "utf8"));
    const trainRange = [config.trainSeed, config.trainSeed + config.trainRuns - 1];
    const evalRange = [config.evalSeed, config.evalSeed + config.evalRuns - 1];
    if (checkpointProvenance.seedRange) {
      assert(
        rangesDisjoint(checkpointProvenance.seedRange, trainRange),
        `Checkpoint training seedRange ${checkpointProvenance.seedRange} overlaps train panel ${trainRange}`,
      );
      assert(
        rangesDisjoint(checkpointProvenance.seedRange, evalRange),
        `Checkpoint training seedRange ${checkpointProvenance.seedRange} overlaps held-out panel ${evalRange}`,
      );
    }
    if (checkpointProvenance.selectionSeedRange) {
      assert(
        rangesDisjoint(checkpointProvenance.selectionSeedRange, trainRange),
        `Checkpoint selectionSeedRange overlaps train panel`,
      );
      assert(
        rangesDisjoint(checkpointProvenance.selectionSeedRange, evalRange),
        `Checkpoint selectionSeedRange overlaps held-out panel`,
      );
    }
  }
} else {
  modelBytes = freshCampaignModel(config.modelSeed, schema);
}

const modelRevision = await sha256(modelBytes);
if (checkpointProvenance?.finalModelRevision) {
  assert.equal(
    modelRevision,
    checkpointProvenance.finalModelRevision,
    "Loaded checkpoint digest does not match checkpoint metadata",
  );
}
const modelU8 = new Uint8Array(modelBytes);
const { tactical: baseTactical, strategic: baseStrategic } = decodeCampaignModel(modelBytes, schema);

const baseFirstStats = summarizeArrayStats(baseTactical.optimizer.first);
const baseSecondStats = summarizeArrayStats(baseTactical.optimizer.second);
const baseWeightsSha256 = await sha256(new Uint8Array(baseTactical.weights.buffer));
const baseFirstSha256 = await sha256(new Uint8Array(baseTactical.optimizer.first.buffer));
const baseSecondSha256 = await sha256(new Uint8Array(baseTactical.optimizer.second.buffer));

if (config.checkpoint) {
  assert(
    baseTactical.optimizer.step > 0,
    `Loaded checkpoint must have Tactical Adam step > 0 (got ${baseTactical.optimizer.step})`,
  );
  assert(
    baseFirstStats.nonZero > 0,
    "Loaded checkpoint Tactical Adam first moment array must contain non-zero entries",
  );
  assert(
    baseSecondStats.nonZero > 0,
    "Loaded checkpoint Tactical Adam second moment array must contain non-zero entries",
  );
}

const trainSplit = await generateSplit(
  "train",
  config.trainSeed,
  config.trainRuns,
  schema,
  modelU8,
  modelRevision,
);
const evalSplit = await generateSplit(
  "held_out",
  config.evalSeed,
  config.evalRuns,
  schema,
  modelU8,
  modelRevision,
);

const trainAllDataset = makeDataset(trainSplit.refs, trainSplit.dictionaryEntries);
const trainMultiDataset = makeDataset(
  trainSplit.refs.filter((r) => !r.isForced),
  trainSplit.dictionaryEntries,
);
const evalDataset = makeDataset(evalSplit.refs, evalSplit.dictionaryEntries);

assert(trainAllDataset.length > 0, "Training dataset is empty");
assert(trainMultiDataset.length > 0, "Multi-action training dataset is empty");
assert(evalDataset.length > 0, "Held-out dataset is empty");

const all3EpochSteps = config.epochs * Math.ceil(trainAllDataset.length / config.batchSize);
const multi3EpochSteps = config.epochs * Math.ceil(trainMultiDataset.length / config.batchSize);
assert(multi3EpochSteps <= all3EpochSteps);

// Score initial checkpoint once on held-out set
const initCp = cloneTacticalCheckpoint(baseTactical);
const initTrainer = new TacticalTrainer(schema, initCp.weights, initCp.optimizer, config.learningRate);
const initHeldOut = scoreHeldOut(initTrainer, evalDataset).summary;

// Score both arms at all endpoints (outside timed runs)
const allScored = await runScoredArm("all_rows", trainAllDataset, baseTactical, schema, evalDataset, {
  common_steps_low: multi3EpochSteps,
  three_epochs: all3EpochSteps,
  common_steps_high: all3EpochSteps,
});
const multiScored = await runScoredArm("multi_action_only", trainMultiDataset, baseTactical, schema, evalDataset, {
  common_steps_low: multi3EpochSteps,
  three_epochs: multi3EpochSteps,
  common_steps_high: all3EpochSteps,
});

// Verify baseTactical was never mutated
assert.equal(await sha256(new Uint8Array(baseTactical.weights.buffer)), baseWeightsSha256);
assert.equal(await sha256(new Uint8Array(baseTactical.optimizer.first.buffer)), baseFirstSha256);
assert.equal(await sha256(new Uint8Array(baseTactical.optimizer.second.buffer)), baseSecondSha256);

// Paired campaign-level uncertainty for multi_action_only - all_rows at each endpoint
const pairedComparisons = {
  three_epochs: compareEndpointPaired(
    multiScored.rawEndpoints.three_epochs,
    allScored.rawEndpoints.three_epochs,
    100000,
  ),
  common_steps_low: compareEndpointPaired(
    multiScored.rawEndpoints.common_steps_low,
    allScored.rawEndpoints.common_steps_low,
    200000,
  ),
  common_steps_high: compareEndpointPaired(
    multiScored.rawEndpoints.common_steps_high,
    allScored.rawEndpoints.common_steps_high,
    300000,
  ),
};

// Repeated clean timing passes (no held-out evaluation interleaved)
const allTimingRuns = [];
const multiTimingRuns = [];
for (let rep = 0; rep < config.repetitions; rep++) {
  const allRep = await runTimedArm(
    trainAllDataset,
    baseTactical,
    schema,
    all3EpochSteps,
    all3EpochSteps,
    multi3EpochSteps,
  );
  assert.equal(allRep.finalWeightsSha256, allScored.finalWeightsSha256, "all_rows timing run diverged");
  allTimingRuns.push(allRep);

  const multiRep = await runTimedArm(
    trainMultiDataset,
    baseTactical,
    schema,
    multi3EpochSteps,
    all3EpochSteps,
    multi3EpochSteps,
  );
  assert.equal(multiRep.finalWeightsSha256, multiScored.finalWeightsSha256, "multi_action_only timing run diverged");
  multiTimingRuns.push(multiRep);
}

function aggregateTiming(runs) {
  return {
    pureUpdate3Epoch: summarizeTimings(runs.map((r) => r.pureUpdate3EpochMs)),
    diagnosticLoss4Passes: summarizeTimings(runs.map((r) => r.diagnosticLossMs)),
    trainWorkerEquivalent3Epoch: summarizeTimings(runs.map((r) => r.trainWorkerEquivalent3EpochMs)),
    pureUpdateCommonLow: summarizeTimings(runs.map((r) => r.pureUpdateCommonLowMs)),
    pureUpdateCommonHigh: summarizeTimings(runs.map((r) => r.pureUpdateCommonHighMs)),
    initialTrainLoss: runs[0].initialTrainLoss,
    epochTrainLosses: runs[0].epochTrainLosses,
  };
}

const allTimings = aggregateTiming(allTimingRuns);
const multiTimings = aggregateTiming(multiTimingRuns);

const report = {
  timestamp: new Date().toISOString(),
  commit: execFileSync("git", ["rev-parse", "HEAD"], { encoding: "utf8" }).trim(),
  host: {
    platform: platform(),
    arch: arch(),
    cpu: cpus()[0]?.model,
    logicalCpus: cpus().length,
    memoryBytes: totalmem(),
    nodeVersion: process.version,
  },
  config,
  checkpoint: {
    source: config.checkpoint ? "file" : "fresh",
    modelRevision,
    architecture: {
      width: config.width,
      heads: config.heads,
      layers: config.layers,
      tacticalVocabSize: schema.vocab_size,
      strategicVocabSize: schema.strategic.vocab_size,
      tacticalParameters: baseTactical.weights.length,
      strategicParameters: baseStrategic.weights.length,
    },
    initialOptimizerStep: baseTactical.optimizer.step,
    parameterCount: baseTactical.weights.length,
    tacticalWeightsSha256: baseWeightsSha256,
    tacticalAdamFirstSha256: baseFirstSha256,
    tacticalAdamSecondSha256: baseSecondSha256,
    tacticalAdamFirst: baseFirstStats,
    tacticalAdamSecond: baseSecondStats,
    provenance: checkpointProvenance
      ? {
          seedRange: checkpointProvenance.seedRange,
          selectionSeedRange: checkpointProvenance.selectionSeedRange ?? null,
          config: checkpointProvenance.config,
          initialModelRevision: checkpointProvenance.initialModelRevision,
          finalModelRevision: checkpointProvenance.finalModelRevision,
        }
      : null,
  },
  stepBudgets: {
    all3EpochSteps,
    multi3EpochSteps,
  },
  splits: {
    train: trainSplit.stats,
    held_out: evalSplit.stats,
  },
  heldOutAtInit: initHeldOut,
  arms: {
    all_rows: {
      trainRows: allScored.trainRows,
      finalWeightsSha256: allScored.finalWeightsSha256,
      endpoints: allScored.endpoints,
      timings: allTimings,
    },
    multi_action_only: {
      trainRows: multiScored.trainRows,
      finalWeightsSha256: multiScored.finalWeightsSha256,
      endpoints: multiScored.endpoints,
      timings: multiTimings,
    },
  },
  pairedComparisons,
  costRatios: {
    threeEpochPureUpdateMultiOverAll: round(
      multiTimings.pureUpdate3Epoch.medianMs / allTimings.pureUpdate3Epoch.medianMs,
      4,
    ),
    threeEpochWorkerEqMultiOverAll: round(
      multiTimings.trainWorkerEquivalent3Epoch.medianMs / allTimings.trainWorkerEquivalent3Epoch.medianMs,
      4,
    ),
    commonLowPureUpdateMultiOverAll: round(
      multiTimings.pureUpdateCommonLow.medianMs / allTimings.pureUpdateCommonLow.medianMs,
      4,
    ),
    commonHighPureUpdateMultiOverAll: round(
      multiTimings.pureUpdateCommonHigh.medianMs / allTimings.pureUpdateCommonHigh.medianMs,
      4,
    ),
  },
};

if (values.output) {
  await writeFile(values.output, JSON.stringify(report, null, 2));
}

console.log(JSON.stringify(report, null, 2));
}
