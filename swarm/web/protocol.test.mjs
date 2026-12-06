import assert from "node:assert/strict";
import test from "node:test";
import { delta, evalId, inventory, ManifestState, maxLeaseMs, pinAuthority, sameManifest, signAdmin, toHex, validate, wireMessage } from "./protocol.mjs";

const room = "experiments";
const revision = "a".repeat(64);
const train = {
  id: "series:2", series_id: "series", round: 2, rounds: 3, phase: "train", workload: "tactical_self_play",
  start_seed: 110, chunk_size: 2, chunk_count: 5, engine_version: "test", model_revision: revision, simulations: 4,
  ascension: 13, width: 32, heads: 4, layers: 2, learning_rate: 0.001, eval_runs: 8, eval_start_seed: 130,
  label: "Wide model",
};

test("learned manifests validate signed settings and the entire training seed span", async () => {
  const { privateKey } = await crypto.subtle.generateKey("Ed25519", true, ["sign", "verify"]);
  const manifest = await signAdmin("manifest", train, room, privateKey);
  assert(manifest.created_at > 0);
  assert.equal(validate({ ...manifest, eval_start_seed: 92 }).eval_runs, 8);
  const { eval_start_seed, ...withoutSeed } = manifest;
  assert.throws(() => validate(withoutSeed), /invalid_message/);
  assert.equal(validate({ ...withoutSeed, eval_runs: 0 }).eval_runs, 0);
  for (const change of [
    { eval_start_seed: 93 }, { eval_start_seed: 100 }, { eval_start_seed: 129 },
    { eval_start_seed: Number.MAX_SAFE_INTEGER }, { eval_runs: 257 }, { start_seed: 0 },
    { width: 31 }, { heads: 3 }, { layers: 5 }, { learning_rate: Infinity }, { ascension: 14 },
    { label: " untrimmed" }, { created_at: 0 }, { phase: "eval" },
  ]) {
    assert.throws(() => validate({ ...manifest, ...change }), /invalid_message/);
    assert(!sameManifest(manifest, { ...manifest, ...change }));
  }

  const heuristic = await signAdmin("manifest", {
    id: "benchmark", workload: "run", start_seed: 0, chunk_size: 1, chunk_count: 1, engine_version: "test",
  }, room, privateKey);
  assert.equal(validate({ ...heuristic, ascension: 13 }).ascension, 13);
  assert.throws(() => validate({ ...heuristic, ascension: -1 }), /invalid_message/);
});

test("signed evaluation manifests and report timestamps survive reconciliation", async () => {
  const keys = await crypto.subtle.generateKey("Ed25519", true, ["sign", "verify"]);
  const authority = await pinAuthority(room, toHex(await crypto.subtle.exportKey("raw", keys.publicKey)));
  const manifest = await signAdmin("manifest", train, room, keys.privateKey);
  const report = await signAdmin("training", {
    manifest_id: train.id, model_revision: "b".repeat(64), initial_loss: 1, examples: 3, optimizer_steps: 3,
    epochs: [[1, 1], [0.9, 1], [0.8, 1]],
  }, room, keys.privateKey);
  const evaluation = await signAdmin("manifest", {
    ...train, id: evalId(train.series_id, train.round), phase: "eval", model_revision: report.model_revision,
    start_seed: train.eval_start_seed, chunk_size: 1, chunk_count: train.eval_runs,
  }, room, keys.privateKey);
  assert.throws(() => validate({ ...evaluation, start_seed: evaluation.start_seed + 1 }), /invalid_message/);
  assert.throws(() => validate({ ...evaluation, chunk_count: evaluation.chunk_count + 1 }), /invalid_message/);
  assert.throws(() => validate({ ...report, completed_at: 0 }), /invalid_message/);

  const trainState = await ManifestState.create(manifest, authority);
  const evalState = await ManifestState.create(evaluation, authority);
  assert(await trainState.acceptTraining(report));
  assert(report.completed_at >= manifest.created_at);
  assert(evaluation.created_at >= report.completed_at);
  const wrongReport = await signAdmin("training", { ...report, manifest_id: evaluation.id }, room, keys.privateKey);
  await assert.rejects(evalState.acceptTraining(wrongReport), /Unexpected training report/);

  const [incomingTrain, incomingReport, incomingEval] = delta(
    new Map([[manifest.id, trainState], [evaluation.id, evalState]]), inventory(new Map()),
  ).map((message) => JSON.parse(JSON.stringify(message)));
  const replica = await ManifestState.create(incomingTrain, authority);
  await replica.acceptTraining(incomingReport);
  assert.deepEqual(replica.training, report);
  const sender = new Map([[manifest.id, trainState]]);
  const receiver = new Map([[manifest.id, replica]]);
  assert.equal(inventory(receiver).manifests[manifest.id].trained, true);
  assert.deepEqual(delta(sender, inventory(receiver)), []);
  const untrained = new Map([[manifest.id, await ManifestState.create(manifest, authority)]]);
  assert.equal(inventory(untrained).manifests[manifest.id].trained, false);
  assert.deepEqual(delta(sender, inventory(untrained)), [report]);
  assert.deepEqual((await ManifestState.create(incomingEval, authority)).manifest, evaluation);
});

test("claim TTL gives skewed peers the same lease duration on their local clocks", async () => {
  const keys = await crypto.subtle.generateKey("Ed25519", true, ["sign", "verify"]);
  const authority = await pinAuthority(room, toHex(await crypto.subtle.exportKey("raw", keys.publicKey)));
  const manifest = await signAdmin("manifest", train, room, keys.privateKey);
  const claim = wireMessage("claim", { manifest_id: manifest.id, chunk_index: 0, peer_id: "worker", ttl_ms: maxLeaseMs });
  for (const now of [1000, 7_201_000]) {
    const state = await ManifestState.create(manifest, authority);
    assert(state.claim(claim, now));
    assert.equal(state.leases(now)[0].expires_at, now + maxLeaseMs);
    assert.equal(state.available(0, now + maxLeaseMs - 1), false);
    assert.equal(state.available(0, now + maxLeaseMs), true);
  }
  for (const ttl_ms of [0, maxLeaseMs + 1, 1.5]) assert.throws(() => validate({ ...claim, ttl_ms }), /invalid_message/);
  const { ttl_ms, ...oldClaim } = claim;
  assert.throws(() => validate({ ...oldClaim, expires_at: 1000 + ttl_ms }), /invalid_message/);
});
