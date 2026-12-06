import assert from "node:assert/strict";
import { test } from "node:test";
import { gzipSync } from "node:zlib";
import { sha256 } from "./blobs.mjs";
import {
  addCampaignAnalytics, encodeCampaignExperience, encodeCampaignRollup, readCampaignExperience,
} from "./campaign_experience.mjs";

const summary = { count: 1, wins: 0, losses: 1, truncated: 0, combats: 0, total_floors: 4 };
const analytics = {
  character: "silent", cards: { BGDefend_G: [0, 0, 1], BGBackflip: [3, 2, 1] },
  relics: ["BGAnchor"], campfire: [1, 1], elites: [1, 0], shops: [1, 1], killed_by: "BGGremlin Nob",
};

test("campaign episode requires analytics for the resolved character", async () => {
  const manifest = { id: "round:1", model_revision: "a".repeat(64), start_seed: 101, chunk_size: 1, character: "all" };
  const result = { chunk_index: 0, summary };
  const episode = (fields) => encodeCampaignExperience(manifest, 0, gzipSync(JSON.stringify(fields)).toString("base64"));
  const fields = [101, summary, [], [], []];
  assert.deepEqual((await readCampaignExperience(episode([...fields, analytics]), manifest, result)).analytics, analytics);

  await assert.rejects(readCampaignExperience(episode(fields), manifest, result), /Invalid campaign episode/);
  for (const overrides of [
    { character: "ironclad" }, { relics: ["BGB", "BGA"] }, { relics: ["BGAnchor", "BGAnchor"] },
    { cards: { BGBackflip: [1, -2, 0] } }, { shops: [0] }, { elites: [1, 2] }, { killed_by: 3 },
  ]) {
    await assert.rejects(
      readCampaignExperience(episode([...fields, { ...analytics, ...overrides }]), manifest, result),
      /Invalid campaign analytics/,
    );
  }
});

test("campaign rollup sums per-character totals and hashes identically in either order", async () => {
  const won = { ...summary, wins: 1, losses: 0, total_floors: 12 };
  const episodes = [
    { summary, analytics },
    { summary: won, analytics: { ...analytics, cards: { BGBackflip: [1, 1, 0] }, killed_by: null } },
    { summary, analytics: { ...analytics, character: "watcher" } },
  ];
  const merge = (episodes) => {
    const rollup = { version: 1, by_character: {} };
    for (const episode of episodes) addCampaignAnalytics(rollup, episode);
    return encodeCampaignRollup(rollup);
  };
  const bytes = merge(episodes);
  assert.equal(await sha256(bytes), await sha256(merge(episodes.toReversed())));
  const json = new TextDecoder().decode(bytes);
  assert.equal(json, '{"by_character":{"silent":{"campfire":[2,2],"cards":{"BGBackflip":[4,3,1,20,1],"BGDefend_G":[0,0,1,0,0]},"elites":[2,0],"floors":16,"killed_by":{"BGGremlin Nob":1},"relics":{"BGAnchor":[2,16,1]},"runs":2,"shops":[2,2],"wins":1},"watcher":{"campfire":[1,1],"cards":{"BGBackflip":[3,2,1,8,0],"BGDefend_G":[0,0,1,0,0]},"elites":[1,0],"floors":4,"killed_by":{"BGGremlin Nob":1},"relics":{"BGAnchor":[1,4,0]},"runs":1,"shops":[1,1],"wins":0}},"version":1}');
});
