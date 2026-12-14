import assert from "node:assert/strict";
import { readFile } from "node:fs/promises";
import test from "node:test";
import { replayCatalog } from "../replay_catalog.js";

test("projects printed card metadata and only describes supported structured effects", async () => {
  const source = new URL("../../../rust/data/board_game_catalog.json", import.meta.url);
  const catalog = replayCatalog(JSON.parse(await readFile(source, "utf8")));
  assert.deepEqual(catalog.cards.BGStrike_R, {
    character: "ironclad", kind: "attack", cost: 1, description: "Deal 1 damage",
  });
  assert.equal(catalog.cards["BGStrike_R+"].description, "Deal 2 damage");
  assert.equal(catalog.cards.BGWhirlwind.cost, "X");
  assert.equal(catalog.cards.BGWhirlwind.description, undefined);
  assert.equal(catalog.cards.BGAscendersBane.cost, undefined);
  assert(catalog.relics.includes("BGAnchor"));
  assert(catalog.potions.includes("BGAttackPotion"));
  assert.equal(catalog.events["BGLiving Wall"].change, "Transform 1 card");
});
