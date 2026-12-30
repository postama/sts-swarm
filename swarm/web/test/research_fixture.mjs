import { otpControlVm, otpEvalId, otpRoundId, otpWireMessage } from "../otp_bridge.mjs";
import { sha256 } from "../blobs.mjs";
import { addCampaignAnalytics, encodeCampaignRollup } from "../campaign_experience.mjs";
import { campaignSchemaFor, freshCampaignModel } from "../campaign_model.mjs";
import { signAdmin, toHex } from "../protocol.mjs";
import { generateRealEpisode, initRecordedCampaigns, packEpisodeBlob } from "./recorded_campaign.mjs";

export async function buildResearchFixture(room, engineVersion, { seriesId, label, evalStartSeed }) {
  await initRecordedCampaigns();

  const keys = await crypto.subtle.generateKey("Ed25519", true, ["sign", "verify"]);
  const pin = toHex(await crypto.subtle.exportKey("raw", keys.publicKey));

  const schema = campaignSchemaFor({ width: 16, layers: 1, heads: 2 });
  const model1Bytes = new Uint8Array(freshCampaignModel(17, schema));
  const model2Bytes = new Uint8Array(freshCampaignModel(31, schema));
  const model1Digest = await sha256(model1Bytes);
  const model2Digest = await sha256(model2Bytes);

  const rollup1 = { version: 1, by_character: Object.create(null) };
  addCampaignAnalytics(rollup1, {
    summary: { count: 1, wins: 0, losses: 1, truncated: 0, total_floors: 4 },
    analytics: {
      character: "ironclad",
      cards: { BGStrike: [1, 1, 0, 0] },
      relics: ["BurningBlood"],
      campfire: [1, 0],
      elites: [1, 0],
      shops: [0, 0],
      killed_by: "JawWorm",
    },
  });
  const rollup1Bytes = new Uint8Array(encodeCampaignRollup(rollup1));
  const rollup1Digest = await sha256(rollup1Bytes);

  const rollup2 = { version: 1, by_character: Object.create(null) };
  addCampaignAnalytics(rollup2, {
    summary: { count: 1, wins: 0, losses: 1, truncated: 0, total_floors: 6 },
    analytics: {
      character: "ironclad",
      cards: { BGDefend: [1, 1, 0, 0] },
      relics: ["BurningBlood"],
      campfire: [0, 1],
      elites: [1, 1],
      shops: [1, 0],
      killed_by: "GremlinNob",
    },
  });
  const rollup2Bytes = new Uint8Array(encodeCampaignRollup(rollup2));
  const rollup2Digest = await sha256(rollup2Bytes);

  const blobs = [
    { digest: rollup1Digest, base64: rollup1Bytes.toBase64() },
    { digest: rollup2Digest, base64: rollup2Bytes.toBase64() },
  ];

  const evalSeeds = Array.from({ length: 4 }, (_, i) => evalStartSeed + i);
  const common = {
    workload: "campaign_self_play",
    character: "all",
    ascension: 0,
    simulations: 2,
    width: 16,
    heads: 2,
    layers: 1,
    learning_rate: 0.003,
    chunk_size: 1,
    eval_runs: evalSeeds.length,
    eval_start_seed: evalStartSeed,
    strategic_replay_rounds: 1,
    tactical_replay_rounds: 3,
    engine_version: engineVersion,
  };

  const train1Ep = await generateRealEpisode(100, model1Bytes, { evaluation: false });
  const eval1Eps = [];
  const eval2Eps = [];
  for (const seed of evalSeeds) {
    eval1Eps.push({ seed, ...(await generateRealEpisode(seed, model1Bytes, { evaluation: true })) });
    eval2Eps.push({ seed, ...(await generateRealEpisode(seed, model2Bytes, { evaluation: true })) });
  }

  // Give the third seed a capped baseline outcome and an uncapped comparison.
  eval1Eps[2].summary = { ...eval1Eps[2].summary, wins: 0, losses: 0, truncated: 1 };
  eval2Eps[2].summary = { ...eval2Eps[2].summary, wins: 0, losses: 1, truncated: 0 };

  const train1Manifest = await signAdmin(otpControlVm, "manifest", {
    ...common,
    series_id: seriesId,
    label,
    id: await otpRoundId(seriesId, 1),
    round: 1,
    rounds: 2,
    phase: "train",
    start_seed: 100,
    chunk_count: 1,
    model_revision: model1Digest,
    created_at: 1_700_000_001_000,
  }, room, keys.privateKey);
  const train1Blob = await packEpisodeBlob(train1Manifest, 0, train1Ep.episodeBase64);
  blobs.push(train1Blob);
  const train1Result = await otpWireMessage("result", {
    manifest_id: train1Manifest.id,
    chunk_index: 0,
    peer_id: "fixture-pub",
    digest: train1Blob.digest,
    summary: train1Ep.summary,
  });
  const train1Report = await signAdmin(otpControlVm, "training", {
    manifest_id: train1Manifest.id,
    model_revision: model2Digest,
    initial_loss: 1.3,
    epochs: [[1.2, 0.3], [1.1, 0.25], [1.0, 0.2]],
    examples: 20,
    optimizer_steps: 4,
    completed_at: 1_700_000_001_500,
    strategic_initial_loss: 0.4,
    strategic_epochs: [[0.3, 0.1], [0.28, 0.09], [0.25, 0.08]],
    strategic_examples: 10,
    strategic_optimizer_steps: 2,
    analytics_revision: rollup1Digest,
  }, room, keys.privateKey);

  const eval1Manifest = await signAdmin(otpControlVm, "manifest", {
    ...common,
    series_id: seriesId,
    label,
    id: await otpEvalId(seriesId, 1),
    round: 1,
    rounds: 2,
    phase: "eval",
    start_seed: evalStartSeed,
    chunk_count: evalSeeds.length,
    model_revision: model1Digest,
    created_at: 1_700_000_002_000,
  }, room, keys.privateKey);
  // Omit the second recording in each round while retaining both announcements.
  const eval1Results = [];
  for (let i = 0; i < eval1Eps.length; i += 1) {
    const blob = await packEpisodeBlob(eval1Manifest, i, eval1Eps[i].episodeBase64);
    if (eval1Eps[i].seed !== evalStartSeed + 1) {
      blobs.push(blob);
    }
    eval1Results.push(await otpWireMessage("result", {
      manifest_id: eval1Manifest.id,
      chunk_index: i,
      peer_id: "fixture-pub",
      digest: blob.digest,
      summary: eval1Eps[i].summary,
    }));
  }

  const train2Manifest = await signAdmin(otpControlVm, "manifest", {
    ...common,
    series_id: seriesId,
    label,
    id: await otpRoundId(seriesId, 2),
    round: 2,
    rounds: 2,
    phase: "train",
    start_seed: 101,
    chunk_count: 1,
    model_revision: model2Digest,
    created_at: 1_700_000_003_000,
  }, room, keys.privateKey);
  const train2Result = await otpWireMessage("result", {
    manifest_id: train2Manifest.id,
    chunk_index: 0,
    peer_id: "fixture-pub",
    digest: train1Blob.digest,
    summary: train1Ep.summary,
  });
  const train2Report = await signAdmin(otpControlVm, "training", {
    manifest_id: train2Manifest.id,
    model_revision: model2Digest,
    initial_loss: 1.0,
    epochs: [[0.95, 0.22], [0.9, 0.2], [0.85, 0.18]],
    examples: 20,
    optimizer_steps: 4,
    completed_at: 1_700_000_003_500,
    strategic_initial_loss: 0.3,
    strategic_epochs: [[0.25, 0.07], [0.22, 0.06], [0.19, 0.05]],
    strategic_examples: 10,
    strategic_optimizer_steps: 2,
    analytics_revision: rollup2Digest,
  }, room, keys.privateKey);

  const eval2Manifest = await signAdmin(otpControlVm, "manifest", {
    ...common,
    series_id: seriesId,
    label,
    id: await otpEvalId(seriesId, 2),
    round: 2,
    rounds: 2,
    phase: "eval",
    start_seed: evalStartSeed,
    chunk_count: evalSeeds.length,
    model_revision: model2Digest,
    created_at: 1_700_000_004_000,
  }, room, keys.privateKey);
  const eval2Results = [];
  for (let i = 0; i < eval2Eps.length; i += 1) {
    const blob = await packEpisodeBlob(eval2Manifest, i, eval2Eps[i].episodeBase64);
    if (eval2Eps[i].seed !== evalStartSeed + 1) {
      blobs.push(blob);
    }
    eval2Results.push(await otpWireMessage("result", {
      manifest_id: eval2Manifest.id,
      chunk_index: i,
      peer_id: "fixture-pub",
      digest: blob.digest,
      summary: eval2Eps[i].summary,
    }));
  }

  const messages = [
    train1Manifest,
    train1Result,
    train1Report,
    eval1Manifest,
    ...eval1Results,
    train2Manifest,
    train2Result,
    train2Report,
    eval2Manifest,
    ...eval2Results,
  ];

  return {
    keys,
    pin,
    room,
    seriesId,
    model1Digest,
    model2Digest,
    messages,
    blobs,
    manifestCount: 4,
  };
}
