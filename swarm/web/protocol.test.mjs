import { otpControlVm } from "./otp_bridge.mjs";
import assert from "node:assert/strict";
import test from "node:test";
import { evalId, finalEvalId, maxLeaseMs, pinAuthority, signAdmin, toHex, validate, verifyAdmin, wireMessage } from "./protocol.mjs";

const room = "experiments";
const revision = "a".repeat(64);
const train = {
  id: "series:2", series_id: "series", round: 2, rounds: 3, phase: "train", workload: "campaign_self_play",
  start_seed: 105, chunk_size: 1, chunk_count: 5, engine_version: "test", model_revision: revision, simulations: 1,
  ascension: 13, width: 32, heads: 4, layers: 2, learning_rate: 0.001, eval_runs: 0,
  character: "all", strategic_replay_rounds: 1, tactical_replay_rounds: 3,
  label: "Wide model",
};

test("learned manifests validate signed settings and the entire training seed span", async () => {
  const { privateKey } = await crypto.subtle.generateKey("Ed25519", true, ["sign", "verify"]);
  const manifest = await signAdmin(otpControlVm, "manifest", { ...train, eval_runs: 8, eval_start_seed: 115 }, room, privateKey);
  assert(manifest.created_at > 0);
  assert.equal(validate({ ...manifest, eval_start_seed: 92 }).eval_runs, 8);
  const { eval_start_seed, ...withoutSeed } = manifest;
  assert.throws(() => validate(withoutSeed), /invalid_message/);
  assert.equal(validate({ ...withoutSeed, eval_runs: 0 }).eval_runs, 0);
  for (const change of [
    { eval_start_seed: 93 }, { eval_start_seed: 100 }, { eval_start_seed: 114 }, { chunk_size: 2 },
    { eval_start_seed: Number.MAX_SAFE_INTEGER }, { eval_runs: 257 }, { start_seed: 0 },
    { width: 31 }, { heads: 3 }, { layers: 5 }, { learning_rate: Infinity }, { ascension: 14 },
    { label: " untrimmed" }, { created_at: 0 }, { phase: "eval" },
  ]) {
    assert.throws(() => validate({ ...manifest, ...change }), /invalid_message/);
  }

  for (const workload of ["combat", "run"]) {
    assert.throws(() => validate({ ...manifest, workload }), /invalid_message/);
  }
});

test("signed series can reach round 200", async () => {
  const { privateKey } = await crypto.subtle.generateKey("Ed25519", true, ["sign", "verify"]);
  const fields = { ...train, id: "series:200", round: 200, rounds: 200, start_seed: 1095 };
  const manifest = await signAdmin(otpControlVm, "manifest", fields, room, privateKey);
  assert.equal(validate(manifest).round, 200);
  assert.throws(() => validate({ ...manifest, rounds: 201 }), /invalid_message/);
});

test("signed evaluation manifests and training reports verify signatures and timestamps", async () => {
  const keys = await crypto.subtle.generateKey("Ed25519", true, ["sign", "verify"]);
  const authority = await pinAuthority(room, toHex(await crypto.subtle.exportKey("raw", keys.publicKey)));
  const manifest = await signAdmin(otpControlVm, "manifest", train, room, keys.privateKey);
  const report = await signAdmin(otpControlVm, "training", {
    manifest_id: train.id, model_revision: "b".repeat(64), initial_loss: 1, examples: 3, optimizer_steps: 3,
    epochs: [[1, 1], [0.9, 1], [0.8, 1]], analytics_revision: "c".repeat(64),
    strategic_initial_loss: 0, strategic_epochs: [], strategic_examples: 0, strategic_optimizer_steps: 0,
  }, room, keys.privateKey);
  const { analytics_revision, ...withoutAnalytics } = report;
  assert.throws(() => validate(withoutAnalytics), /invalid_message/);
  const evaluation = await signAdmin(otpControlVm, "manifest", {
    ...train, eval_runs: 8, eval_start_seed: 115, id: evalId(train.series_id, train.round), phase: "eval", model_revision: report.model_revision,
    start_seed: 115, chunk_count: 8,
  }, room, keys.privateKey);
  assert.throws(() => validate({ ...evaluation, start_seed: evaluation.start_seed + 1 }), /invalid_message/);
  assert.throws(() => validate({ ...evaluation, chunk_count: evaluation.chunk_count + 1 }), /invalid_message/);
  assert.throws(() => validate({ ...report, completed_at: 0 }), /invalid_message/);

  await verifyAdmin(otpControlVm, manifest, authority);
  await verifyAdmin(otpControlVm, report, authority);
  await verifyAdmin(otpControlVm, evaluation, authority);
  assert(report.completed_at >= manifest.created_at);
  assert(evaluation.created_at >= report.completed_at);
  await assert.rejects(verifyAdmin(otpControlVm, { ...report, examples: 4 }, authority), /invalid_admin_signature/);
});

test("extending a signed manifest checks the entire expanded seed plan", async () => {
  const { privateKey } = await crypto.subtle.generateKey("Ed25519", true, ["sign", "verify"]);
  const original = { ...train, rounds: 2, eval_runs: 8, eval_start_seed: 115 };
  const extension = { ...original, id: "series:3", round: 3, rounds: 3, start_seed: 110 };
  await signAdmin(otpControlVm, "manifest", original, room, privateKey);
  await signAdmin(otpControlVm, "manifest", extension, room, privateKey);
  await signAdmin(otpControlVm, "manifest", { ...extension, eval_start_seed: 92 }, room, privateKey);
  await assert.rejects(signAdmin(otpControlVm, "manifest", { ...extension, rounds: 4 }, room, privateKey), /invalid_message/);
  await assert.rejects(signAdmin(otpControlVm, "manifest", { ...extension, eval_start_seed: 114 }, room, privateKey), /invalid_message/);
  await assert.rejects(signAdmin(otpControlVm, "manifest", { ...extension, eval_start_seed: 93 }, room, privateKey), /invalid_message/);
});

test("claim messages require bounded relative ttl_ms and reject expires_at", () => {
  const claim = wireMessage("claim", { manifest_id: train.id, chunk_index: 0, peer_id: "worker", ttl_ms: maxLeaseMs });
  assert.equal(validate(claim).ttl_ms, maxLeaseMs);
  for (const ttl_ms of [0, maxLeaseMs + 1, 1.5]) assert.throws(() => validate({ ...claim, ttl_ms }), /invalid_message/);
  const { ttl_ms, ...oldClaim } = claim;
  assert.throws(() => validate({ ...oldClaim, expires_at: 1000 + ttl_ms }), /invalid_message/);
});

test("signed gradient batches carry a bounded relative TTL", async () => {
  const { publicKey, privateKey } = await crypto.subtle.generateKey("Ed25519", true, ["sign", "verify"]);
  const authority = await pinAuthority(room, toHex(await crypto.subtle.exportKey("raw", publicKey)));
  const body = { id: revision, parent_id: train.id, parent_revision: 0, input_digest: revision };
  const batch = await signAdmin(otpControlVm, "gradient_batch", { ...body, ttl_ms: 35_000 }, room, privateKey);
  await verifyAdmin(otpControlVm, batch, authority);
  await assert.rejects(verifyAdmin(otpControlVm, { ...batch, ttl_ms: 34_999 }, authority), /invalid_admin_signature/);
  for (const ttl_ms of [0, 35_001, 1.5]) {
    assert.throws(() => validate({ ...batch, ttl_ms }), /invalid_message/);
  }
  const { ttl_ms, ...withoutTtl } = batch;
  assert.throws(() => validate({ ...withoutTtl, expires_at: 1000 + ttl_ms }), /invalid_message/);
});

test("a result requires a consistent single-campaign summary", () => {
  const summary = {
    count: 1, wins: 0, losses: 1, truncated: 0, hp: 0, decisions: 25, act_ii: 0, act_iii: 0,
    total_floors: 3, combats: 2, combat_wins: 1, combat_hp: 5, combat_deck_size: 20, card_claims: 1, card_skips: 0,
  };
  const result = wireMessage("result", {
    manifest_id: train.id, chunk_index: 0, peer_id: "worker", digest: revision, summary,
  });
  const { total_floors, ...incomplete } = summary;
  for (const invalid of [incomplete, { ...summary, count: 2 }, { ...summary, truncated: 1 },
    { ...summary, act_iii: 1 }, { ...summary, combat_wins: 3 }]) {
    assert.throws(() => validate({ ...result, summary: invalid }), /invalid_message/);
  }
});

test("launch provenance fields enforce fresh and resume consistency while allowing historical manifests", async () => {
  const { privateKey } = await crypto.subtle.generateKey("Ed25519", true, ["sign", "verify"]);
  const round1 = { ...train, id: "series:1", round: 1, start_seed: 100 };
  const parent = "b".repeat(64);

  const fresh = await signAdmin(otpControlVm, "manifest", {
    ...round1, launch_mode: "fresh", optimizer_state: "fresh", init_seed: 777,
  }, room, privateKey);
  assert.equal(validate(fresh).init_seed, 777);

  const resumed = await signAdmin(otpControlVm, "manifest", {
    ...round1, model_revision: parent, launch_mode: "resume", optimizer_state: "restored",
    parent_model_revision: parent,
  }, room, privateKey);
  assert.equal(validate(resumed).parent_model_revision, parent);

  const resumedRound2 = await signAdmin(otpControlVm, "manifest", {
    ...train, launch_mode: "resume", optimizer_state: "restored", parent_model_revision: parent,
  }, room, privateKey);
  assert.equal(validate(resumedRound2).parent_model_revision, parent);

  const historical = await signAdmin(otpControlVm, "manifest", round1, room, privateKey);
  assert.equal(validate(historical).launch_mode, undefined);

  for (const invalid of [
    { ...fresh, optimizer_state: "restored" },
    { ...fresh, init_seed: -1 },
    { ...fresh, parent_model_revision: parent },
    { ...resumed, optimizer_state: "fresh" },
    { ...resumed, init_seed: 1 },
    { ...resumed, parent_model_revision: "not-hex" },
    { ...resumed, model_revision: revision },
    { ...historical, launch_mode: "fresh" },
    { ...historical, init_seed: 101 },
    { ...historical, parent_model_revision: parent },
    { ...historical, optimizer_state: "fresh" },
  ]) {
    assert.throws(() => validate(invalid), /invalid_message/);
  }
});

test("final panel evaluation manifests validate role, id, and reject misuse on train or dev eval", async () => {
  const { privateKey } = await crypto.subtle.generateKey("Ed25519", true, ["sign", "verify"]);
  const baselineRev = "1".repeat(64);
  const candidateRev = "2".repeat(64);
  const baseFields = {
    ...train,
    round: 1,
    rounds: 1,
    phase: "eval",
    eval_panel: "final",
    eval_runs: 4,
    eval_start_seed: 2_000_000,
    start_seed: 2_000_000,
    chunk_count: 4,
  };
  const baseline = await signAdmin(otpControlVm, "manifest", {
    ...baseFields,
    id: finalEvalId(train.series_id, "baseline"),
    eval_role: "baseline",
    model_revision: baselineRev,
  }, room, privateKey);
  const candidate = await signAdmin(otpControlVm, "manifest", {
    ...baseFields,
    id: finalEvalId(train.series_id, "candidate"),
    eval_role: "candidate",
    model_revision: candidateRev,
  }, room, privateKey);

  assert.equal(validate(baseline).eval_panel, "final");
  assert.equal(validate(baseline).eval_role, "baseline");
  assert.equal(validate(candidate).eval_role, "candidate");

  const { eval_role: _dropRole, ...withoutRole } = baseline;
  const { eval_panel: _dropPanel, ...withoutPanel } = baseline;
  for (const invalid of [
    withoutRole,
    withoutPanel,
    { ...baseline, eval_panel: "development" },
    { ...baseline, eval_role: "other" },
    { ...baseline, id: evalId(train.series_id, 1) },
    { ...baseline, id: finalEvalId(train.series_id, "candidate") },
    { ...train, eval_panel: "final", eval_role: "baseline" },
  ]) {
    assert.throws(() => validate(invalid), /invalid_message/);
  }
});

test("signed lifecycle reissue_chunks requires active status and strictly ascending chunk indices", async () => {
  const { privateKey } = await crypto.subtle.generateKey("Ed25519", true, ["sign", "verify"]);
  const valid = await signAdmin(otpControlVm, "lifecycle", {
    manifest_id: "series-1:1",
    status: "active",
    revision: 1,
    reissue_chunks: [0, 3],
  }, "main", privateKey);
  assert.deepEqual(validate(valid).reissue_chunks, [0, 3]);

  for (const body of [
    { manifest_id: "series-1:1", status: "paused", revision: 2, reissue_chunks: [0] },
    { manifest_id: "series-1:1", status: "active", revision: 2, reissue_chunks: [] },
    { manifest_id: "series-1:1", status: "active", revision: 2, reissue_chunks: [2, 2] },
    { manifest_id: "series-1:1", status: "active", revision: 2, reissue_chunks: [3, 1] },
  ]) {
    await assert.rejects(() => signAdmin(otpControlVm, "lifecycle", body, "main", privateKey), /invalid_message/);
  }
});
