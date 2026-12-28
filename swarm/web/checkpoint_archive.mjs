import { sha256 } from "./blobs.mjs";
import { encodeCampaignRollup, readCampaignExperience } from "./campaign_experience.mjs";
import { campaignSchemaFor, decodeCampaignModel } from "./campaign_model.mjs";

const hex64 = /^[0-9a-f]{64}$/;

function assertHex64(value, label) {
  if (typeof value !== "string" || !hex64.test(value)) {
    throw new Error(`Invalid ${label}: expected 64-char lowercase hex SHA-256`);
  }
}

function assertFiniteTensors(value, label) {
  if (value instanceof Float32Array) {
    if (value.length === 0) throw new Error(`Empty Float32Array at ${label}`);
    for (let i = 0; i < value.length; i++) {
      if (!Number.isFinite(value[i])) throw new Error(`Non-finite value in ${label} at index ${i}`);
    }
    return 1;
  }
  if (Array.isArray(value)) {
    let count = 0;
    for (let i = 0; i < value.length; i++) count += assertFiniteTensors(value[i], `${label}[${i}]`);
    return count;
  }
  if (value && typeof value === "object") {
    let count = 0;
    for (const [k, v] of Object.entries(value)) count += assertFiniteTensors(v, `${label}.${k}`);
    return count;
  }
  throw new Error(`Unexpected tensor container at ${label}`);
}

function assertOptimizerState(optimizer, expectedStep, label) {
  if (!optimizer || !Number.isInteger(optimizer.step) || optimizer.step < 0) {
    throw new Error(`Invalid ${label} optimizer step`);
  }
  if (expectedStep !== undefined && optimizer.step !== expectedStep) {
    throw new Error(`${label} optimizer step mismatch: got ${optimizer.step}, expected ${expectedStep}`);
  }
  assertFiniteTensors(optimizer.first, `${label}.first`);
  assertFiniteTensors(optimizer.second, `${label}.second`);
  if (optimizer.first.length !== optimizer.second.length) {
    throw new Error(`Invalid ${label} Adam moment lengths`);
  }
  for (let i = 0; i < optimizer.second.length; i++) {
    if (optimizer.second[i] < 0) throw new Error(`Negative Adam second moment in ${label} at index ${i}`);
  }
}

function assertModelWeights(weights, label) {
  const count = assertFiniteTensors(weights, `${label}.weights`);
  if (!count) throw new Error(`Empty ${label} model weights`);
}

export async function exportCheckpointArchive({
  manifest,
  training = null,
  modelBytes,
  analyticsBytes = null,
  provenance,
  sampledReplay = null,
  controlVm,
  validateMessage,
}) {
  await validateProtocolMessage(manifest, { controlVm, validateMessage });
  if (training) await validateProtocolMessage(training, { controlVm, validateMessage });
  const modelU8 = modelBytes instanceof Uint8Array ? modelBytes : new Uint8Array(modelBytes);
  const modelRevision = await sha256(modelU8);
  const expectedRevision = training ? training.model_revision : manifest.model_revision;
  if (modelRevision !== expectedRevision) {
    throw new Error(`Checkpoint SHA-256 mismatch: ${modelRevision} !== ${expectedRevision}`);
  }
  const schema = campaignSchemaFor(manifest);
  const decoded = decodeCampaignModel(modelU8, schema);

  let metrics = null;
  if (training) {
    if (!analyticsBytes) throw new Error("Trained checkpoint archive requires analytics rollup bytes");
    const analyticsU8 = analyticsBytes instanceof Uint8Array ? analyticsBytes : new Uint8Array(analyticsBytes);
    const analyticsRevision = await sha256(analyticsU8);
    if (analyticsRevision !== training.analytics_revision) {
      throw new Error(`Analytics SHA-256 mismatch: ${analyticsRevision} !== ${training.analytics_revision}`);
    }
    const rollup = JSON.parse(new TextDecoder().decode(analyticsU8));
    metrics = {
      analytics_revision: analyticsRevision,
      rollup,
      tactical: {
        initial_loss: training.initial_loss,
        epochs: training.epochs,
        examples: training.examples,
        optimizer_steps: training.optimizer_steps,
      },
      strategic: {
        initial_loss: training.strategic_initial_loss,
        epochs: training.strategic_epochs,
        examples: training.strategic_examples,
        optimizer_steps: training.strategic_optimizer_steps,
      },
    };
  }

  let replay = null;
  if (sampledReplay) {
    const expU8 = sampledReplay.bytes instanceof Uint8Array
      ? sampledReplay.bytes
      : new Uint8Array(sampledReplay.bytes);
    const expDigest = await sha256(expU8);
    if (expDigest !== sampledReplay.result.digest) {
      throw new Error(`Sampled replay SHA-256 mismatch: ${expDigest} !== ${sampledReplay.result.digest}`);
    }
    replay = {
      chunk_index: sampledReplay.result.chunk_index,
      seed: manifest.start_seed + sampledReplay.result.chunk_index,
      result: sampledReplay.result,
      experience_base64: expU8.toBase64(),
    };
  }

  return {
    format: "spire-checkpoint-archive",
    version: 1,
    exported_at: new Date().toISOString(),
    manifest,
    training,
    provenance: {
      engine_version: provenance.engine_version,
      rust_wasm_sha256: provenance.rust_wasm_sha256,
      schema_sha256: provenance.schema_sha256,
      trainer_sha256: provenance.trainer_sha256,
      pinned_trainer: Boolean(provenance.pinned_trainer),
    },
    checkpoint: {
      format: "SWC2",
      model_revision: modelRevision,
      byte_length: modelU8.byteLength,
      tactical_optimizer_steps: decoded.tactical.optimizer.step,
      strategic_optimizer_steps: decoded.strategic.optimizer.step,
      bytes_base64: modelU8.toBase64(),
    },
    metrics,
    sampled_replay: replay,
  };
}

export async function verifyCheckpointArchive(archive, { verifyReplay = true, controlVm, validateMessage } = {}) {
  if (!archive || archive.format !== "spire-checkpoint-archive" || archive.version !== 1) {
    throw new Error("Unsupported checkpoint archive format");
  }
  const { manifest, training, provenance, checkpoint, metrics, sampled_replay: replay } = archive;
  await validateProtocolMessage(manifest, { controlVm, validateMessage });
  if (training) await validateProtocolMessage(training, { controlVm, validateMessage });

  assertHex64(provenance?.engine_version, "provenance.engine_version");
  assertHex64(provenance?.rust_wasm_sha256, "provenance.rust_wasm_sha256");
  assertHex64(provenance?.schema_sha256, "provenance.schema_sha256");
  assertHex64(provenance?.trainer_sha256, "provenance.trainer_sha256");
  if (provenance.engine_version !== manifest.engine_version) {
    throw new Error("Archive provenance engine_version does not match manifest");
  }
  if (!provenance.pinned_trainer) {
    throw new Error("Archive provenance indicates trainer was not pinned");
  }

  const modelBytes = Uint8Array.fromBase64(checkpoint.bytes_base64, { lastChunkHandling: "strict" });
  const actualModelRevision = await sha256(modelBytes);
  const expectedModelRevision = training ? training.model_revision : manifest.model_revision;
  if (actualModelRevision !== checkpoint.model_revision || actualModelRevision !== expectedModelRevision) {
    throw new Error("Archive checkpoint SHA-256 verification failed");
  }

  const schema = campaignSchemaFor(manifest);
  const decoded = decodeCampaignModel(modelBytes, schema);
  assertModelWeights(decoded.tactical.weights, "tactical");
  assertModelWeights(decoded.strategic.weights, "strategic");
  assertOptimizerState(
    decoded.tactical.optimizer,
    training ? training.optimizer_steps : checkpoint.tactical_optimizer_steps,
    "tactical",
  );
  assertOptimizerState(
    decoded.strategic.optimizer,
    training ? training.strategic_optimizer_steps : checkpoint.strategic_optimizer_steps,
    "strategic",
  );

  let verifiedAnalytics = null;
  if (training) {
    if (!metrics?.rollup) throw new Error("Missing metrics rollup for trained checkpoint");
    const canonicalRollup = new Uint8Array(encodeCampaignRollup(metrics.rollup));
    const rollupRevision = await sha256(canonicalRollup);
    if (rollupRevision !== training.analytics_revision || rollupRevision !== metrics.analytics_revision) {
      throw new Error("Archive analytics rollup SHA-256 verification failed");
    }
    verifiedAnalytics = { analytics_revision: rollupRevision, characters: Object.keys(metrics.rollup.by_character ?? {}) };
  }

  let verifiedReplay = null;
  if (replay && verifyReplay) {
    const expBytes = Uint8Array.fromBase64(replay.experience_base64, { lastChunkHandling: "strict" });
    const expDigest = await sha256(expBytes);
    if (expDigest !== replay.result.digest) {
      throw new Error("Archive sampled replay SHA-256 verification failed");
    }
    const episode = await readCampaignExperience(expBytes, manifest, replay.result);
    verifiedReplay = {
      chunk_index: replay.chunk_index,
      seed: replay.seed,
      digest: expDigest,
      combats: episode.summary.combats,
      floors: episode.summary.total_floors,
      strategic_rows: episode.strategic.length,
    };
  }

  return {
    ok: true,
    model_revision: actualModelRevision,
    modelBytes,
    decoded,
    provenance,
    analytics: verifiedAnalytics,
    replay: verifiedReplay,
  };
}

async function validateProtocolMessage(message, { controlVm, validateMessage }) {
  if (validateMessage) return validateMessage(message);
  let vm = controlVm;
  if (!vm && typeof process !== "undefined" && process.versions?.node) {
    ({ otpControlVm: vm } = await import("./otp_bridge.mjs"));
  }
  if (!vm) throw new Error("OTP control VM is required to validate checkpoint protocol records");
  const result = await vm.controlCall(["validate", message]);
  if (!result?.ok) throw new Error(result?.error ?? "invalid_message");
  return result.message;
}
