import { evalId, roundId, signAdmin, toHex, wireMessage } from "./protocol.mjs";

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
    const manifest = await signAdmin("manifest", {
      ...baseManifest,
      id: evalId(seriesId, round),
      round,
      phase: "eval",
      start_seed: 1_000_000,
      chunk_count: floors.length,
      model_revision: modelRevision,
      created_at: 1_700_000_000_000 + round * 1000,
    }, room, keys.privateKey);
    const results = floors.map((total_floors, chunk_index) => wireMessage("result", {
      manifest_id: manifest.id,
      chunk_index,
      peer_id: "fixture-peer",
      digest: `${round}${String(chunk_index).padStart(63, "0")}`,
      summary: makeChunkSummary(total_floors, capped.has(chunk_index)),
    }));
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
  const train5 = await signAdmin("manifest", {
    ...baseManifest,
    id: roundId(seriesId, 5),
    round: 5,
    phase: "train",
    start_seed: 109,
    chunk_count: 2,
    model_revision: "4".repeat(64),
    created_at: 1_700_000_005_000,
  }, room, keys.privateKey);
  const train5Results = includeTrainResults
    ? [6, 7].map((total_floors, chunk_index) => wireMessage("result", {
      manifest_id: train5.id,
      chunk_index,
      peer_id: "fixture-peer",
      digest: `5${String(chunk_index).padStart(63, "0")}`,
      summary: makeChunkSummary(total_floors, false),
    }))
    : [];
  const training5 = await signAdmin("training", {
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
