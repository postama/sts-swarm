import assert from "node:assert/strict";
import test from "node:test";
import { gzipSync } from "node:zlib";
import { sha256 } from "./blobs.mjs";
import { encodeBrowserModel } from "./browser_model.mjs";
import { encodeCampaignExperience } from "./campaign_experience.mjs";
import { campaignSchemaFor, decodeCampaignModel, encodeCampaignModel, freshCampaignModel } from "./campaign_model.mjs";
import { ManifestState, pinAuthority, signAdmin, toHex, validate } from "./protocol.mjs";

test("all-truncated campaign rounds publish a revision and continue Tactical training", async () => {
  const room = "campaign";
  const keys = await crypto.subtle.generateKey("Ed25519", true, ["sign", "verify"]);
  const authority = await pinAuthority(room, toHex(await crypto.subtle.exportKey("raw", keys.publicKey)));
  const settings = {
    series_id: "series", rounds: 2, phase: "train", workload: "campaign_self_play", engine_version: "test",
    chunk_size: 1, chunk_count: 1, character: "ironclad", ascension: 0, simulations: 1, eval_runs: 0,
    tactical_replay_rounds: 3, strategic_replay_rounds: 1, width: 8, layers: 1, heads: 1, learning_rate: 0.001,
  };
  const schema = campaignSchemaFor(settings);
  const initial = decodeCampaignModel(freshCampaignModel(42, schema), schema);
  initial.strategic.optimizer.step = 7;
  initial.strategic.optimizer.first[0] = -0.25;
  initial.strategic.optimizer.second[0] = 0.5;
  let model = encodeCampaignModel(
    encodeBrowserModel(initial.strategic.weights, initial.strategic.optimizer, schema.strategic),
    encodeBrowserModel(initial.tactical.weights, initial.tactical.optimizer, schema),
  );

  const messages = [];
  globalThis.self = { postMessage: (data) => messages.push(data) };
  try {
    await import("./train_worker.mjs");
    const zeros = (size) => Array(size).fill(0);
    const frame = [[[zeros(28), 0], [zeros(28), 0]], [1], [[zeros(24), 0, [], [zeros(22)], [0]]]];
    const analytics = { character: "ironclad", cards: {}, relics: [], campfire: [0, 0], elites: [0, 0], shops: [0, 0], killed_by: null };
    const chunks = [];

    for (const round of [1, 2]) {
      const manifest = await signAdmin("manifest", {
        ...settings, id: `series:${round}`, round, start_seed: 100 + round, model_revision: await sha256(model),
      }, room, keys.privateKey);
      const summary = { count: 1, wins: 0, losses: 0, truncated: 1, combats: 2 - round, total_floors: 1 };
      const tactical = round === 1 ? [{ value: [1, 0.5], frames: [[frame, [1], 0]] }] : [];
      const episode = [manifest.start_seed, summary, [0], tactical, [[]], analytics];
      const bytes = encodeCampaignExperience(manifest, 0, gzipSync(JSON.stringify(episode)).toString("base64"));
      chunks.push({ bytes, manifest, result: { chunk_index: 0, summary } });
      messages.length = 0;
      await self.onmessage({ data: { model, chunks, seed: manifest.start_seed, manifest } });

      const { bytes: trained, analyticsBytes, ...fields } = messages.at(-1);
      assert.equal(fields.error, undefined);
      assert.deepEqual(messages.slice(0, -1).map(({ brain }) => brain), Array(3).fill("Tactical"));
      assert.equal(fields.strategic_examples, 0);
      assert.deepEqual(fields.strategic_epochs, []);
      assert.equal(fields.strategic_optimizer_steps, 7);
      assert.equal(fields.examples, 1);
      assert(fields.optimizer_steps > decodeCampaignModel(model, schema).tactical.optimizer.step);
      assert.deepEqual(decodeCampaignModel(trained, schema).strategic, initial.strategic);

      const report = await signAdmin("training", {
        ...fields, manifest_id: manifest.id, model_revision: await sha256(trained),
        analytics_revision: await sha256(analyticsBytes),
      }, room, keys.privateKey);
      assert.equal(validate({ ...report, strategic_optimizer_steps: 0 }).strategic_optimizer_steps, 0);
      assert.throws(() => validate({ ...report, strategic_examples: 1 }), /invalid_message/);
      assert.throws(() => validate({ ...report, strategic_optimizer_steps: -1 }), /invalid_message/);
      const state = await ManifestState.create(manifest, authority);
      assert(await state.acceptTraining(report));
      model = trained;
    }
  } finally {
    delete globalThis.self;
  }
});
