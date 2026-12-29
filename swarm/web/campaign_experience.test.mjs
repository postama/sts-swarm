import assert from "node:assert/strict";
import { readFile } from "node:fs/promises";
import { test } from "node:test";
import { gzipSync } from "node:zlib";
import { sha256 } from "./blobs.mjs";
import {
  addCampaignAnalytics, campaignPlaybackPayload, encodeCampaignExperience, encodeCampaignRollup, readCampaignExperience,
} from "./campaign_experience.mjs";
import { campaignSchemaFor, freshCampaignModel } from "./campaign_model.mjs";
import initWasm, { playback_campaign, run_campaign, warmup_catalog } from "./rust_wasm/spire_wasm.js";

const summary = { count: 1, wins: 0, losses: 1, truncated: 0, combats: 0, total_floors: 4, decisions: 3 };
const analytics = {
  character: "silent", cards: { BGDefend_G: [0, 0, 1], BGBackflip: [3, 2, 1] },
  relics: ["BGAnchor"], campfire: [1, 1], elites: [1, 0], shops: [1, 1], killed_by: "BGGremlin Nob",
};
const diagnostics = {
  status: "lost",
  run_phase: "lost",
  combat_phase: null,
  tactical: {
    search: 0, forced: 0, belief_fallback: 0, handoff: 0,
    trained_search: 0, trained_forced: 0, trained_belief_fallback: 0,
    unfinished_search: 0, unfinished_forced: 0, unfinished_belief_fallback: 0,
    repeated_states: 0,
  },
  strategic: { policy: 0, trained: 0, forced: 3, combat_finishes: 0 },
};

test("campaign episode requires analytics and valid diagnostics for the resolved character", async () => {
  const manifest = { id: "round:1", model_revision: "a".repeat(64), start_seed: 101, chunk_size: 1, character: "all" };
  const result = { chunk_index: 0, summary };
  const episode = (fields) => encodeCampaignExperience(manifest, 0, gzipSync(JSON.stringify(fields)).toString("base64"));
  const fields = [101, summary, [], [], []];
  const parsed = await readCampaignExperience(episode([...fields, analytics, diagnostics]), manifest, result);
  assert.deepEqual(parsed.analytics, analytics);
  assert.deepEqual(parsed.diagnostics, diagnostics);

  await assert.rejects(readCampaignExperience(episode(fields), manifest, result), /Invalid campaign episode/);
  await assert.rejects(readCampaignExperience(episode([...fields, analytics]), manifest, result), /Invalid campaign episode/);
  for (const overrides of [
    { character: "ironclad" }, { relics: ["BGB", "BGA"] }, { relics: ["BGAnchor", "BGAnchor"] },
    { cards: { BGBackflip: [1, -2, 0] } }, { shops: [0] }, { elites: [1, 2] }, { killed_by: 3 },
  ]) {
    await assert.rejects(
      readCampaignExperience(episode([...fields, { ...analytics, ...overrides }, diagnostics]), manifest, result),
      /Invalid campaign analytics/,
    );
  }
  for (const overrides of [
    { status: "won" },
    { status: "unknown" },
    { run_phase: "bogus" },
    { combat_phase: "bogus" },
    { tactical: { ...diagnostics.tactical, search: 1 } },
    { strategic: { ...diagnostics.strategic, forced: 2 } },
  ]) {
    await assert.rejects(
      readCampaignExperience(episode([...fields, analytics, { ...diagnostics, ...overrides }]), manifest, result),
      /Invalid campaign rollout diagnostics/,
    );
  }
});

test("campaign rollup sums per-character totals including capped diagnostics and hashes identically in either order", async () => {
  const won = { ...summary, wins: 1, losses: 0, total_floors: 12 };
  const wonDiagnostics = { ...diagnostics, status: "won", run_phase: "won" };
  const capped = { ...summary, wins: 0, losses: 0, truncated: 1, total_floors: 1, decisions: 5 };
  const cappedDiagnostics = {
    status: "combat_limit",
    run_phase: "combat",
    combat_phase: "play",
    tactical: {
      search: 3, forced: 1, belief_fallback: 0, handoff: 0,
      trained_search: 0, trained_forced: 0, trained_belief_fallback: 0,
      unfinished_search: 3, unfinished_forced: 1, unfinished_belief_fallback: 0,
      repeated_states: 2,
    },
    strategic: { policy: 0, trained: 0, forced: 1, combat_finishes: 0 },
  };
  const episodes = [
    { summary, analytics, diagnostics },
    { summary: won, analytics: { ...analytics, cards: { BGBackflip: [1, 1, 0] }, killed_by: null }, diagnostics: wonDiagnostics },
    { summary: capped, analytics: { ...analytics, character: "watcher", killed_by: null }, diagnostics: cappedDiagnostics },
  ];
  const merge = (list) => {
    const rollup = { version: 1, by_character: {} };
    for (const episode of list) addCampaignAnalytics(rollup, episode);
    return encodeCampaignRollup(rollup);
  };
  const bytes = merge(episodes);
  assert.equal(await sha256(bytes), await sha256(merge(episodes.toReversed())));
  const parsed = JSON.parse(new TextDecoder().decode(bytes));
  assert.equal(parsed.version, 1);
  assert.deepEqual(parsed.by_character.silent.diagnostics.by_status, { lost: 1, won: 1 });
  assert.deepEqual(parsed.by_character.silent.diagnostics.by_phase, { lost: 1, won: 1 });
  assert.deepEqual(parsed.by_character.watcher.diagnostics.by_status, { combat_limit: 1 });
  assert.deepEqual(parsed.by_character.watcher.diagnostics.by_phase, { "combat:play": 1 });
  assert.equal(parsed.by_character.watcher.diagnostics.tactical.unfinished_search, 3);
  assert.equal(parsed.by_character.watcher.diagnostics.tactical.repeated_states, 2);
});

test("browser reporting path exposes verified diagnostics for one capped run and one completed combat", async () => {
  const wasmBytes = await readFile(new URL("./rust_wasm/spire_wasm_bg.wasm", import.meta.url));
  await initWasm({ module_or_path: wasmBytes });
  warmup_catalog();

  const arch = { width: 16, heads: 2, layers: 1 };
  const modelBytes = new Uint8Array(freshCampaignModel(101, campaignSchemaFor(arch)));
  const modelRevision = await sha256(modelBytes);

  // 1. Capped run (stops mid-combat at max_decisions: 10).
  const cappedOut = JSON.parse(
    run_campaign(
      JSON.stringify({ seed: 101, simulations: 1, ascension: 0, evaluation: true, character: "ironclad", max_decisions: 10, ...arch }),
      modelBytes,
    ),
  );
  assert.equal(cappedOut.summary.truncated, 1);
  assert.equal(cappedOut.diagnostics.status, "decision_limit");
  assert.equal(cappedOut.diagnostics.run_phase, "combat");
  assert.notEqual(cappedOut.diagnostics.combat_phase, null);

  const cappedManifest = { id: "m3:capped", model_revision: modelRevision, start_seed: 101, chunk_size: 1, character: "ironclad" };
  const cappedGz = gzipSync(Buffer.from(cappedOut.raw, "utf8")).toString("base64");
  const cappedEp = await readCampaignExperience(
    encodeCampaignExperience(cappedManifest, 0, cappedGz),
    cappedManifest,
    { chunk_index: 0, summary: cappedOut.summary },
  );
  assert.deepEqual(cappedEp.diagnostics, cappedOut.diagnostics);
  assert.deepEqual(campaignPlaybackPayload(cappedEp), [
    cappedEp.strategic, cappedEp.tactical.map((c) => c.selected ?? c.frames.map((row) => row[2])), cappedEp.summary, cappedEp.diagnostics,
  ]);
  const cappedPlayback = JSON.parse(
    playback_campaign(
      101n,
      "ironclad",
      0,
      JSON.stringify(campaignPlaybackPayload(cappedEp)),
    ),
  );
  assert.equal(cappedPlayback.error, undefined);
  assert.equal(cappedPlayback.summary.outcome, "capped");
  assert.equal(cappedPlayback.diagnostics.status, "decision_limit");

  // 2. Completed run with completed combats.
  const completeOut = JSON.parse(
    run_campaign(
      JSON.stringify({ seed: 101, simulations: 1, ascension: 0, evaluation: true, character: "ironclad", ...arch }),
      modelBytes,
    ),
  );
  assert.equal(completeOut.summary.truncated, 0);
  assert(completeOut.summary.combats >= 1);
  assert(completeOut.diagnostics.status === "won" || completeOut.diagnostics.status === "lost");

  const completeManifest = { id: "m3:complete", model_revision: modelRevision, start_seed: 101, chunk_size: 1, character: "ironclad" };
  const completeGz = gzipSync(Buffer.from(completeOut.raw, "utf8")).toString("base64");
  const completeEp = await readCampaignExperience(
    encodeCampaignExperience(completeManifest, 0, completeGz),
    completeManifest,
    { chunk_index: 0, summary: completeOut.summary },
  );
  assert.deepEqual(completeEp.diagnostics, completeOut.diagnostics);
  assert.deepEqual(campaignPlaybackPayload(completeEp), [
    completeEp.strategic.map((row) => row[1]), completeEp.tactical.map((c) => c.selected ?? c.frames.map((row) => row[2])),
    completeEp.summary, completeEp.diagnostics,
  ]);
  // Each physical copy occupies one row, including duplicate mechanics groups.
  const [firstBoard] = completeEp.tactical[0].frames[0][0];
  const knownDraw = firstBoard.filter(([fields]) => fields[8] === 1);
  assert(knownDraw.length > 1);
  assert(knownDraw.every(([fields]) => fields[26] === 0));
  assert(new Set(knownDraw.map(([, mechanics]) => mechanics)).size < knownDraw.length);
  const completePlayback = JSON.parse(
    playback_campaign(
      101n,
      "ironclad",
      0,
      JSON.stringify(campaignPlaybackPayload(completeEp)),
    ),
  );
  assert.equal(completePlayback.error, undefined);
  assert.equal(completePlayback.diagnostics.status, completeEp.diagnostics.status);

  // Aggregate both into a single campaign report rollup.
  const rollup = { version: 1, by_character: {} };
  addCampaignAnalytics(rollup, cappedEp);
  addCampaignAnalytics(rollup, completeEp);
  const report = rollup.by_character.ironclad.diagnostics;
  assert.equal(report.by_status.decision_limit, 1);
  assert.equal(report.by_status[completeEp.diagnostics.status], 1);
  assert(report.tactical.trained_search + report.tactical.trained_forced > 0);
  assert(report.tactical.unfinished_search + report.tactical.unfinished_forced > 0);
});
