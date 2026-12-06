import assert from "node:assert/strict";
import test from "node:test";
import { campaignCharacter, characterBadges, entityName, entityTags, formatCatalogKey } from "./entity_meta.js";

test("formats card, relic, and encounter keys while preserving upgrades", () => {
  for (const [key, name] of [
    ["BoardGame:BGFlameBarrier_R", "Flame Barrier"], ["BGDefend_G", "Defend"], ["BGZap_B", "Zap"],
    ["BGVigilance_P", "Vigilance"], ["BGStrike_W+", "Strike+"], ["BoardGame:HPBoost", "HP Boost"],
    ["BoardGame:2 Louse", "2 Louse"],
  ]) assert.equal(formatCatalogKey(key), name);
  assert.equal(entityName({ key: "BGApotheosis+", name: "Localized name+" }), "Localized name+");
  assert.equal(entityName({ key: "BGApotheosis+" }), "Apotheosis+");
});

test("resolves campaign characters and provides display badges and entity tags", () => {
  const badges = [100, 101, 102, 103].map((seed) => characterBadges[campaignCharacter("all", seed)]);
  assert.deepEqual(badges.map(({ name }) => name), ["Ironclad", "Silent", "Defect", "Watcher"]);
  assert.equal(new Set(badges.map(({ color }) => color)).size, 4);
  assert.equal(campaignCharacter("silent", 102), "silent");
  assert.deepEqual(Object.values(entityTags).map(({ label }) => label), ["Card", "Relic", "Enemy"]);
});
