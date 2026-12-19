import assert from "node:assert/strict";
import test from "node:test";
import { enemyNames, floorResources, offeredSelections, replayError, roomTitle, stepLabel, targetName } from "./replay_trace.js";

test("targets exact enemy ids and preserves duplicate labels when a copy disappears", () => {
  const first = { id: "@enemy/0", name: "Slime" };
  const second = { id: "@enemy/1", name: "Slime" };
  const action = { kind: "play", target: "Slime", target_id: second.id };
  const names = enemyNames({ turns: [{ enemies: [first, second] }, { enemies: [second], actions: [action] }] });
  assert.equal(names.get(first.id), "Slime 1");
  assert.equal(targetName(action, names), "Slime 2");
  assert.equal(targetName({ target: "Summon" }, names), "Summon");
});

test("formats structured decisions and matches reward copies without guessing", () => {
  const reward = { kind: "reward", action: "skip", reward: "normal" };
  const card = { key: "one", name: "Strike" };
  const upgrade = { key: "one+", name: "Strike+" };
  assert.equal(stepLabel(reward), "Skip card reward");
  assert.equal(stepLabel({ kind: "reaction", label: "Reaction · 1" }), "Resolve reaction");
  assert.equal(roomTitle({ kind: "event", decisions: [{ event: "BGBig Fish" }] }), "Big Fish");
  const { offers, separateSelections } = offeredSelections([card, card, upgrade], [card, upgrade]);
  assert.deepEqual(offers.map(x => x.selected), [false, false, true]);
  assert.deepEqual(separateSelections, [card]);
});

test("omits unavailable historical values even when a final summary is present", () => {
  assert.deepEqual(floorResources({ final_deck: [{ key: "one" }], hp: 9 }), []);
  assert.deepEqual(floorResources({ before: { hp: 7 }, after: { hp: 0 } }), [
    { label: "Health", icon: "heart", before: 7, after: 0 },
  ]);
  assert.deepEqual([...enemyNames({ turns: [{}] })], []);
  assert.equal(replayError("This experience or model is outside the retained replay window.").title, "Replay record unavailable");
  const expired = replayError("This experience is outside the retained replay window.");
  assert.match(expired.detail, /retention policy/);
  const failed = replayError("Waiting for peer blob abcd1234");
  assert.equal(failed.title, "Replay record unavailable");
  assert.match(failed.detail, /Retry when a peer/);
  assert.match(replayError("This chunk has no verified result.").detail, /no verified result/);
  assert.equal(replayError("Experience SHA-256 mismatch.").title, "Recording verification failed");
});
