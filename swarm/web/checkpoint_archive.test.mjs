import { otpControlVm } from "./otp_bridge.mjs";
import assert from "node:assert/strict";
import { readFile } from "node:fs/promises";
import test from "node:test";
import { gzipSync } from "node:zlib";
import { sha256 } from "./blobs.mjs";
import { encodeCampaignExperience } from "./campaign_experience.mjs";
import { campaignSchemaFor, freshCampaignModel } from "./campaign_model.mjs";
import { exportCheckpointArchive, verifyCheckpointArchive } from "./checkpoint_archive.mjs";
import { signAdmin } from "./protocol.mjs";
import initWasm, { run_campaign, warmup_catalog } from "./rust_wasm/spire_wasm.js";

let wasmReady = false;
async function ensureWasm() {
  if (wasmReady) return;
  const wasmBytes = await readFile(new URL("./rust_wasm/spire_wasm_bg.wasm", import.meta.url));
  await initWasm({ module_or_path: wasmBytes });
  warmup_catalog();
  wasmReady = true;
}

test("exports, loads, and verifies a trained checkpoint archive with Adam state, provenance, metrics, and replay offline", async () => {
  await ensureWasm();
  const { privateKey } = await crypto.subtle.generateKey("Ed25519", true, ["sign", "verify"]);
  const provenance = {
    engine_version: "a".repeat(64),
    rust_wasm_sha256: "b".repeat(64),
    schema_sha256: "c".repeat(64),
    trainer_sha256: "d".repeat(64),
    pinned_trainer: true,
  };

  const startModel = freshCampaignModel(101, campaignSchemaFor({ width: 16, heads: 2, layers: 1 }));
  const startModelBytes = new Uint8Array(startModel);
  const startRevision = await sha256(startModelBytes);

  const manifest = await signAdmin(otpControlVm, "manifest", {
    id: "archive-test:1",
    series_id: "archive-test",
    round: 1,
    rounds: 2,
    phase: "train",
    workload: "campaign_self_play",
    start_seed: 101,
    chunk_size: 1,
    chunk_count: 1,
    engine_version: provenance.engine_version,
    model_revision: startRevision,
    simulations: 1,
    ascension: 0,
    width: 16,
    heads: 2,
    layers: 1,
    learning_rate: 0.003,
    eval_runs: 0,
    character: "ironclad",
    strategic_replay_rounds: 1,
    tactical_replay_rounds: 3,
    launch_mode: "fresh",
    optimizer_state: "fresh",
    init_seed: 101,
  }, "main", privateKey);

  const { raw, summary } = JSON.parse(run_campaign(JSON.stringify({
    seed: 101,
    character: "ironclad",
    ascension: 0,
    simulations: 1,
    evaluation: false,
  }), startModelBytes));
  const expBytes = encodeCampaignExperience(
    manifest,
    0,
    gzipSync(Buffer.from(raw, "utf8")).toString("base64"),
  );
  const expDigest = await sha256(expBytes);
  const result = {
    type: "result",
    protocol_version: 3,
    manifest_id: manifest.id,
    chunk_index: 0,
    peer_id: "worker-1",
    digest: expDigest,
    summary,
  };

  // Train one round through train_worker.mjs.
  let listener;
  const prevSelf = globalThis.self;
  globalThis.self = { postMessage(msg) { listener?.(msg); } };
  await import("./train_worker.mjs");
  const onmessage = globalThis.self.onmessage;
  const trained = await new Promise((resolve, reject) => {
    listener = (msg) => {
      if (msg.error) reject(new Error(msg.error));
      else if (!msg.epoch) resolve(msg);
    };
    void onmessage({
      data: {
        model: startModelBytes.slice().buffer,
        chunks: [{ bytes: expBytes.slice(), manifest, result }],
        seed: manifest.start_seed,
        manifest,
      },
    });
  });
  globalThis.self = prevSelf;

  const trainedBytes = new Uint8Array(trained.bytes);
  const analyticsBytes = new Uint8Array(trained.analyticsBytes);
  const { bytes: _b, analyticsBytes: _a, ...reportFields } = trained;
  const training = await signAdmin(otpControlVm, "training", {
    manifest_id: manifest.id,
    model_revision: await sha256(trainedBytes),
    analytics_revision: await sha256(analyticsBytes),
    ...reportFields,
  }, "main", privateKey);

  const archive = await exportCheckpointArchive({
    manifest,
    training,
    modelBytes: trainedBytes,
    analyticsBytes,
    provenance,
    sampledReplay: { bytes: expBytes, result },
  });

  // Round-trip through JSON to verify offline serialization.
  const loaded = JSON.parse(JSON.stringify(archive));
  const verified = await verifyCheckpointArchive(loaded);
  assert.equal(verified.ok, true);
  assert.equal(verified.model_revision, training.model_revision);
  assert.equal(verified.decoded.tactical.optimizer.step, training.optimizer_steps);
  assert.equal(verified.decoded.strategic.optimizer.step, training.strategic_optimizer_steps);
  assert.equal(verified.analytics.analytics_revision, training.analytics_revision);
  assert.equal(verified.replay.digest, expDigest);
  assert.equal(verified.replay.seed, 101);
  assert.ok(verified.replay.floors >= 0);

  // Tampering with checkpoint bytes or trainer pinning fails verification.
  await assert.rejects(
    verifyCheckpointArchive({ ...loaded, provenance: { ...loaded.provenance, pinned_trainer: false } }),
    /not pinned/,
  );
  const tamperedBytes = trainedBytes.slice();
  tamperedBytes[tamperedBytes.length - 1] ^= 0xff;
  await assert.rejects(
    verifyCheckpointArchive({ ...loaded, checkpoint: { ...loaded.checkpoint, bytes_base64: tamperedBytes.toBase64() } }),
    /SHA-256 verification failed/,
  );
});
