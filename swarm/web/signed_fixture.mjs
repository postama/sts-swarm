import { otpControlVm } from "./otp_bridge.mjs";
import { signAdmin, toHex } from "./protocol.mjs";

const formatId = (kind, seriesId, arg) => otpControlVm.controlCall(["format_id", kind, seriesId, arg]);
async function wireMessage(type, body) {
  const result = await otpControlVm.controlCall(["wire_message", type, body]);
  if (!result?.ok) throw new Error(result?.error ?? "invalid_message");
  return result.message;
}

function makeChunkSummary(total_floors, isCapped) {
  return {
    count: 1,
    wins: 0,
    losses: isCapped ? 0 : 1,
    truncated: isCapped ? 1 : 0,
    hp: isCapped ? 12 : 0,
    decisions: 40 + total_floors * 8,
    act_ii: Number(total_floors >= 8),
    act_iii: 0,
    total_floors,
    combats: total_floors,
    combat_wins: Math.max(0, total_floors - 1),
    combat_hp: total_floors * 8,
    combat_deck_size: total_floors * 11,
    card_claims: total_floors,
    card_skips: 1,
  };
}

export async function buildSignedFixture(room, engineVersion, { includeTrainResults = false } = {}) {
  const keys = await crypto.subtle.generateKey("Ed25519", true, ["sign", "verify"]);
  const pin = toHex(await crypto.subtle.exportKey("raw", keys.publicKey));
  const backup = {
    room,
    publicKey: pin,
    privateKey: toHex(await crypto.subtle.exportKey("pkcs8", keys.privateKey)),
  };
  const seriesId = "paired-m5-fixture";
  const baseManifest = {
    series_id: seriesId,
    rounds: 5,
    workload: "campaign_self_play",
    character: "all",
    ascension: 0,
    simulations: 4,
    width: 16,
    heads: 2,
    layers: 1,
    learning_rate: 0.003,
    chunk_size: 1,
    eval_runs: 7,
    eval_start_seed: 1_000_000,
    strategic_replay_rounds: 1,
    tactical_replay_rounds: 3,
    engine_version: engineVersion,
  };

  const makeEval = async (round, floors, cappedIndices, modelRevision) => {
    const capped = new Set(cappedIndices);
    const manifest = await signAdmin(otpControlVm, "manifest", {
      ...baseManifest,
      id: await formatId("eval", seriesId, round),
      round,
      phase: "eval",
      start_seed: 1_000_000,
      chunk_count: floors.length,
      model_revision: modelRevision,
      created_at: 1_700_000_000_000 + round * 1000,
    }, room, keys.privateKey);
    const results = await Promise.all(floors.map((total_floors, chunk_index) => wireMessage("result", {
      manifest_id: manifest.id,
      chunk_index,
      peer_id: "fixture-peer",
      digest: `${round}${String(chunk_index).padStart(63, "0")}`,
      summary: makeChunkSummary(total_floors, capped.has(chunk_index)),
    })));
    return { manifest, results };
  };

  // 7 mixed-character seeds (1000000..1000006):
  //   ironclad: seeds 1000000 (4 -> 8, baseline capped), 1000004 (5 -> 7)
  //   silent:   seeds 1000001 (6 -> 6), 1000005 (3 -> 7)
  //   defect:   seeds 1000002 (4 -> 3), 1000006 (5 -> 9)
  //   watcher:  seed  1000003 (7 -> 10)  [n = 1 small character group]
  const eval1 = await makeEval(1, [4, 6, 4, 7, 5, 3, 5], [0], "1".repeat(64));
  const eval2 = await makeEval(2, [8, 6, 3, 10, 7, 7, 9], [], "2".repeat(64));
  // Add a signed Round 5 training manifest + training report so Rounds 1 & 2 age out of the 3-round replay window.
  // Round 5 has eval_runs: 7 and no eval manifest, so when train5 results are present a normal signer would auto-advance.
  const train5 = await signAdmin(otpControlVm, "manifest", {
    ...baseManifest,
    id: await formatId("round", seriesId, 5),
    round: 5,
    phase: "train",
    start_seed: 109,
    chunk_count: 2,
    model_revision: "4".repeat(64),
    created_at: 1_700_000_005_000,
  }, room, keys.privateKey);
  const train5Results = includeTrainResults
    ? await Promise.all([6, 7].map((total_floors, chunk_index) => wireMessage("result", {
      manifest_id: train5.id,
      chunk_index,
      peer_id: "fixture-peer",
      digest: `5${String(chunk_index).padStart(63, "0")}`,
      summary: makeChunkSummary(total_floors, false),
    })))
    : [];
  const training5 = await signAdmin(otpControlVm, "training", {
    manifest_id: train5.id,
    model_revision: "5".repeat(64),
    initial_loss: 1.5,
    epochs: [[1.2, 0.4], [1.1, 0.3], [1.0, 0.2]],
    examples: 100,
    optimizer_steps: 21,
    completed_at: 1_700_000_006_000,
    strategic_initial_loss: 0.5,
    strategic_epochs: [[0.4, 0.2], [0.3, 0.2], [0.2, 0.1]],
    strategic_examples: 20,
    strategic_optimizer_steps: 6,
    analytics_revision: "a".repeat(64),
  }, room, keys.privateKey);

  return {
    keys,
    pin,
    backup,
    eval1,
    eval2,
    train5,
    train5Results,
    training5,
    messages: [
      eval1.manifest, ...eval1.results,
      eval2.manifest, ...eval2.results,
      train5, ...train5Results, training5,
    ],
  };
}

/**
 * Multi-series signed fixture for Milestone 1 CLI reporting verification:
 * - series-alpha-regression: launched earliest, latest activity #1; 3 completed rounds
 *   (R1->R2 improvement, R2->R3 held-out regression despite lower training loss) + reserved final panel.
 * - series-beta-sparse: launched second, latest activity #2; R1 complete, R2 gap, R3 missing
 *   training report & in-progress eval (3/7), R4 incompatible eval (different eval_start_seed).
 * - series-gamma-noeval: launched latest, latest activity #3; eval_runs=0 (no scheduled eval),
 *   resume provenance, R2 in-progress train.
 * - series-delta-older: launched between alpha & beta, latest activity #4 (outside --limit 3);
 *   can receive a new Round 2 on reconnect to verify live list-order updates.
 */
async function signFixtureAdmin(type, body, room, privateKey) {
  return signAdmin(otpControlVm, type, body, room, privateKey);
}

export async function buildThreeSeriesFixture(room, engineVersion) {
  const keys = await crypto.subtle.generateKey("Ed25519", true, ["sign", "verify"]);
  const pin = toHex(await crypto.subtle.exportKey("raw", keys.publicKey));
  const backup = {
    room,
    publicKey: pin,
    privateKey: toHex(await crypto.subtle.exportKey("pkcs8", keys.privateKey)),
  };

  const common = {
    workload: "campaign_self_play",
    character: "all",
    ascension: 0,
    simulations: 4,
    width: 16,
    heads: 2,
    layers: 1,
    learning_rate: 0.003,
    chunk_size: 1,
    strategic_replay_rounds: 1,
    tactical_replay_rounds: 3,
    engine_version: engineVersion,
  };

  const makeTrain = async (seriesId, round, opts) => {
    const manifest = await signFixtureAdmin("manifest", {
      ...common,
      series_id: seriesId,
      id: await formatId("round", seriesId, round),
      round,
      rounds: opts.rounds,
      phase: "train",
      start_seed: opts.startSeed ?? (100 + round * 10),
      chunk_count: opts.chunkCount ?? 2,
      eval_runs: opts.evalRuns ?? 7,
      eval_start_seed: opts.evalRuns === 0 ? 0 : (opts.evalStartSeed ?? 1_000_000),
      model_revision: opts.inputModel,
      created_at: opts.createdAt,
      ...(opts.character ? { character: opts.character } : {}),
      ...(opts.ascension != null ? { ascension: opts.ascension } : {}),
      ...(opts.label ? { label: opts.label } : {}),
      ...(opts.launchMode ? { launch_mode: opts.launchMode } : {}),
      ...(opts.initSeed != null ? { init_seed: opts.initSeed } : {}),
      ...(opts.parentModelRevision ? { parent_model_revision: opts.parentModelRevision } : {}),
      ...(opts.optimizerState ? { optimizer_state: opts.optimizerState } : {}),
    }, room, keys.privateKey);

    const results = await Promise.all((opts.floors ?? [5, 6]).map((total_floors, chunk_index) => wireMessage("result", {
      manifest_id: manifest.id,
      chunk_index,
      peer_id: "fixture-peer",
      digest: `a${String(round).padStart(2, "0")}${String(chunk_index).padStart(61, "0")}`,
      summary: makeChunkSummary(total_floors, false),
    })));

    const training = opts.completedAt != null
      ? await signFixtureAdmin("training", {
        manifest_id: manifest.id,
        model_revision: opts.trainedModel,
        initial_loss: opts.initialLoss ?? 1.5,
        epochs: opts.epochs ?? [[1.3, 0.4], [1.15, 0.3], [1.0, 0.25]],
        examples: 100,
        optimizer_steps: 20,
        completed_at: opts.completedAt,
        strategic_initial_loss: opts.strategicInitialLoss ?? 0.5,
        strategic_epochs: opts.strategicEpochs ?? [[0.45, 0.2], [0.35, 0.15], [0.25, 0.12]],
        strategic_examples: 20,
        strategic_optimizer_steps: 6,
        analytics_revision: opts.analyticsRevision ?? "c".repeat(64),
      }, room, keys.privateKey)
      : null;

    return { manifest, results, training, messages: [manifest, ...results, ...(training ? [training] : [])] };
  };

  const makeEval = async (seriesId, round, floors, opts) => {
    const capped = new Set(opts.capped ?? []);
    const isFinal = opts.evalPanel === "final";
    const manifest = await signFixtureAdmin("manifest", {
      ...common,
      series_id: seriesId,
      id: await formatId(isFinal ? "final_eval" : "eval", seriesId, isFinal ? opts.evalRole : round),
      round,
      rounds: opts.rounds,
      phase: "eval",
      start_seed: opts.evalStartSeed ?? 1_000_000,
      eval_start_seed: opts.evalStartSeed ?? 1_000_000,
      eval_runs: opts.evalRuns ?? floors.length,
      chunk_count: opts.chunkCount ?? floors.length,
      model_revision: opts.modelRevision,
      created_at: opts.createdAt,
      ...(opts.label ? { label: opts.label } : {}),
      ...(isFinal ? { eval_panel: "final", eval_role: opts.evalRole } : {}),
    }, room, keys.privateKey);

    const results = await Promise.all(floors.map((total_floors, chunk_index) => wireMessage("result", {
      manifest_id: manifest.id,
      chunk_index,
      peer_id: "fixture-peer",
      digest: `${String(round).padStart(2, "0")}${String(chunk_index).padStart(62, "0")}`,
      summary: makeChunkSummary(total_floors, capped.has(chunk_index)),
    })));

    return { manifest, results, messages: [manifest, ...results] };
  };

  // --- Series 1: Alpha (launched earliest @ 1_000, latest activity #1 @ 55_000) ---
  const alphaId = "series-alpha-regression";
  const aTrain1 = await makeTrain(alphaId, 1, {
    label: "Alpha Baseline",
    rounds: 4,
    inputModel: "0".repeat(64),
    trainedModel: "1".repeat(64),
    createdAt: 1_700_000_001_000,
    completedAt: 1_700_000_002_000,
    launchMode: "fresh",
    initSeed: 42,
    optimizerState: "fresh",
    epochs: [[1.45, 0.42], [1.32, 0.35], [1.2, 0.3]],
    strategicEpochs: [[0.58, 0.22], [0.50, 0.18], [0.42, 0.15]],
  });
  const aEval1 = await makeEval(alphaId, 1, [4, 6, 4, 7, 5, 3, 5], {
    label: "Alpha Baseline",
    rounds: 4,
    capped: [0],
    modelRevision: "1".repeat(64),
    createdAt: 1_700_000_003_000,
  });
  const aTrain2 = await makeTrain(alphaId, 2, {
    label: "Alpha Baseline",
    rounds: 4,
    inputModel: "1".repeat(64),
    trainedModel: "2".repeat(64),
    createdAt: 1_700_000_012_000,
    completedAt: 1_700_000_014_000,
    epochs: [[1.15, 0.3], [1.05, 0.26], [0.95, 0.22]],
    strategicEpochs: [[0.40, 0.15], [0.34, 0.12], [0.28, 0.10]],
  });
  const aEval2 = await makeEval(alphaId, 2, [8, 6, 3, 10, 7, 7, 9], {
    label: "Alpha Baseline",
    rounds: 4,
    modelRevision: "2".repeat(64),
    createdAt: 1_700_000_015_000,
  });
  const aTrain3 = await makeTrain(alphaId, 3, {
    label: "Alpha Baseline",
    rounds: 4,
    inputModel: "2".repeat(64),
    trainedModel: "3".repeat(64),
    createdAt: 1_700_000_045_000,
    completedAt: 1_700_000_050_000,
    floors: [8, 9],
    epochs: [[0.85, 0.2], [0.76, 0.17], [0.68, 0.14]],
    strategicEpochs: [[0.24, 0.08], [0.20, 0.06], [0.16, 0.05]],
  });
  const aEval3 = await makeEval(alphaId, 3, [3, 4, 3, 5, 4, 2, 4], {
    label: "Alpha Baseline",
    rounds: 4,
    capped: [0],
    modelRevision: "3".repeat(64),
    createdAt: 1_700_000_055_000,
  });
  const aFinalBaseline = await makeEval(alphaId, 4, [7, 8], {
    label: "Alpha Baseline",
    rounds: 4,
    evalPanel: "final",
    evalRole: "baseline",
    evalStartSeed: 9_000_000,
    evalRuns: 2,
    chunkCount: 2,
    modelRevision: "1".repeat(64),
    createdAt: 1_700_000_052_000,
  });

  // --- Series 2: Beta sparse/partial (launched @ 10_000, latest activity #2 @ 35_000) ---
  const betaId = "series-beta-sparse";
  const bTrain1 = await makeTrain(betaId, 1, {
    label: "Beta Sparse",
    rounds: 5,
    inputModel: "0".repeat(64),
    trainedModel: "b".repeat(64),
    createdAt: 1_700_000_010_000,
    completedAt: 1_700_000_011_000,
    launchMode: "fresh",
    initSeed: 99,
    optimizerState: "fresh",
  });
  const bEval1 = await makeEval(betaId, 1, [5, 5, 6, 6, 5, 4, 6], {
    label: "Beta Sparse",
    rounds: 5,
    modelRevision: "b".repeat(64),
    createdAt: 1_700_000_012_000,
  });
  // Round 2 intentionally omitted (gap).
  // Round 3: train complete but missing training report; eval in progress (3/7 chunks).
  const bTrain3 = await makeTrain(betaId, 3, {
    label: "Beta Sparse",
    rounds: 5,
    inputModel: "b".repeat(64),
    createdAt: 1_700_000_030_000,
    completedAt: null,
  });
  const bEval3Partial = await makeEval(betaId, 3, [6, 5, 7], {
    label: "Beta Sparse",
    rounds: 5,
    evalRuns: 7,
    chunkCount: 7,
    modelRevision: "b".repeat(64),
    createdAt: 1_700_000_032_000,
  });
  // Round 4: completed eval with incompatible eval_start_seed.
  const bEval4Incompatible = await makeEval(betaId, 4, [6, 7, 5, 7, 6, 5, 8], {
    label: "Beta Sparse",
    rounds: 5,
    evalStartSeed: 2_000_000,
    modelRevision: "d".repeat(64),
    createdAt: 1_700_000_035_000,
  });

  // --- Series 3: Gamma no-eval (launched latest @ 20_000, latest activity #3 @ 25_000) ---
  const gammaId = "series-gamma-noeval";
  const gTrain1 = await makeTrain(gammaId, 1, {
    label: "Gamma Ironclad No-Eval",
    rounds: 3,
    character: "ironclad",
    ascension: 1,
    evalRuns: 0,
    inputModel: "2".repeat(64),
    trainedModel: "e".repeat(64),
    createdAt: 1_700_000_020_000,
    completedAt: 1_700_000_023_000,
    launchMode: "resume",
    parentModelRevision: "2".repeat(64),
    optimizerState: "restored",
  });
  const gTrain2InProgress = await makeTrain(gammaId, 2, {
    label: "Gamma Ironclad No-Eval",
    rounds: 3,
    character: "ironclad",
    ascension: 1,
    evalRuns: 0,
    chunkCount: 2,
    floors: [7],
    inputModel: "e".repeat(64),
    createdAt: 1_700_000_025_000,
    completedAt: null,
  });

  // --- Series 4: Delta older (launched @ 5_000, latest activity #4 @ 8_000; excluded by --limit 3) ---
  const deltaId = "series-delta-older";
  const dTrain1 = await makeTrain(deltaId, 1, {
    label: "Delta Older",
    rounds: 3,
    inputModel: "0".repeat(64),
    trainedModel: "f".repeat(64),
    createdAt: 1_700_000_005_000,
    completedAt: 1_700_000_007_000,
    launchMode: "fresh",
    initSeed: 7,
    optimizerState: "fresh",
  });
  const dEval1 = await makeEval(deltaId, 1, [4, 5, 4, 5, 4, 5, 4], {
    label: "Delta Older",
    rounds: 3,
    modelRevision: "f".repeat(64),
    createdAt: 1_700_000_008_000,
  });

  const buildDeltaRound2Update = async () => {
    const dTrain2 = await makeTrain(deltaId, 2, {
      label: "Delta Older",
      rounds: 3,
      inputModel: "f".repeat(64),
      trainedModel: "9".repeat(64),
      createdAt: 1_700_000_085_000,
      completedAt: 1_700_000_088_000,
    });
    const dEval2 = await makeEval(deltaId, 2, [7, 8, 7, 8, 7, 8, 7], {
      label: "Delta Older",
      rounds: 3,
      modelRevision: "9".repeat(64),
      createdAt: 1_700_000_090_000,
    });
    return [...dTrain2.messages, ...dEval2.messages];
  };

  return {
    keys,
    pin,
    backup,
    series: {
      alpha: alphaId,
      beta: betaId,
      gamma: gammaId,
      delta: deltaId,
    },
    alphaEval1: aEval1,
    alphaEval2: aEval2,
    alphaEval3: aEval3,
    messages: [
      ...aTrain1.messages,
      ...aEval1.messages,
      ...aTrain2.messages,
      ...aEval2.messages,
      ...aTrain3.messages,
      ...aEval3.messages,
      ...aFinalBaseline.messages,
      ...bTrain1.messages,
      ...bEval1.messages,
      ...bTrain3.messages,
      ...bEval3Partial.messages,
      ...bEval4Incompatible.messages,
      ...gTrain1.messages,
      ...gTrain2InProgress.messages,
      ...dTrain1.messages,
      ...dEval1.messages,
    ],
    buildDeltaRound2Update,
  };
}
