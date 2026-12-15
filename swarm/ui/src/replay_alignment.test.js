import assert from "node:assert/strict";
import { readFile } from "node:fs/promises";
import test from "node:test";
import { compileModule } from "svelte/compiler";
import { alignReplays } from "./replay_alignment.js";

const source = await readFile(new URL("./run_playback.svelte.js", import.meta.url), "utf8");
const { js } = compileModule(source, { generate: "client" });
const code = js.code.replace("svelte/internal/client", import.meta.resolve("svelte/internal/client"))
  .replace("./replay_steps.js", import.meta.resolve("./replay_steps.js"));
const { RunPlayback } = await import(`data:text/javascript,${encodeURIComponent(code)}`);
const cursor = (floors) => {
  const playback = new RunPlayback();
  playback.complete(floors);
  return playback;
};
const room = (floor, room, overrides) => ({ act: 1, floor, room, kind: "event", ...overrides });
const play = (card) => ({ kind: "play", card: { key: card } });
const turn = (number, ...actions) => ({ number, actions, enemy_before: { hp: 8 }, enemy_after: { hp: 7 } });
const reward = (action, offered = ["a"]) => ({ kind: "reward", action, reward: "normal",
  offered: offered.map((key) => ({ key })), selected: action === "claim" ? [{ key: offered[0] }] : [] });

function assertAlignment(a, b) {
  const result = alignReplays(a, b);
  const swapped = alignReplays(b, a);
  assert.deepEqual(result.timeline.map(({ steps }) => steps),
    swapped.timeline.map(({ steps }) => steps.toReversed()));
  for (const [side, playback] of [a, b].entries()) {
    assert.deepEqual(result.timeline.flatMap(({ steps }) => steps[side] == null ? [] : [steps[side]]),
      playback.steps.map((_, index) => index));
  }
  return result;
}

test("retains repeated bosses, divergence, reconvergence and an extra act", () => {
  const boss = room(3, "boss", { kind: "boss" });
  const a = cursor([room(1, "shared"), room(2, "event"), boss, boss]);
  const b = cursor([room(1, "shared"), room(2, "elite", { kind: "elite" }), boss, boss, room(1, "next", { act: 2 })]);
  const { route, differences } = assertAlignment(a, b);
  assert.deepEqual(route.map(({ indices, equivalent }) => [indices, equivalent]), [
    [[0, 0], true], [[1, 1], false], [[2, 2], true], [[3, 3], true], [[undefined, 4], false],
  ]);
  assert.deepEqual(differences, [1, 4]);
});

test("anchors actions within turns and keeps rewards after unequal combat lengths", () => {
  const combat = (actions, outcome, choice) => room(4, "battle", {
    kind: "combat", combat: { encounter: "Slime", turns: actions, outcome },
    decisions: [{ kind: "begin_combat" }, choice], after: { hp: outcome === "won" ? 4 : 0 },
  });
  const a = cursor([combat([turn(1, play("strike"), play("defend"))], "lost", reward("skip"))]);
  const b = cursor([combat([turn(1, play("defend")), turn(2, play("strike"))], "won", reward("claim", ["b"]))]);
  const { timeline } = assertAlignment(a, b);
  assert.deepEqual(timeline.map(({ steps }) => steps), [
    [0, 0], [1, undefined], [2, 1], [3, 2], [undefined, 3], [undefined, 4], [4, 5],
  ]);
  assert.deepEqual(timeline[4].positions, [3, 3]);
  assert(timeline.at(-1).differences.includes("Different recorded offers"));
  assert(timeline.at(-1).differences.includes("Encounter outcome differs"));
  const select = (i) => timeline[i].positions.forEach((index, side) => [a, b][side].jumpToStep(index));
  select(3);
  const before = [a.index, b.index];
  select(4);
  select(3);
  assert.deepEqual([a.index, b.index], before);
});

test("identical traces and cosmetic or generated fields do not fabricate change", () => {
  const battle = (id, label) => room(1, "combat", { kind: "combat", combat: { encounter: "Beasts", turns: [{
    number: 1, enemies: [{ id, name: "Beast" }], actions: [{ ...play("strike"), target_id: id, label }, { kind: "discard", label }],
  }] } });
  const a = cursor([battle("generated-1", "One"), { floor: 2, act: 1, kind: "event" }]);
  assert.deepEqual(assertAlignment(a, a).differences, []);
  const b = cursor([battle("generated-2", "Two"), { floor: 2, act: 1, kind: "event" }]);
  assert.deepEqual(assertAlignment(a, b).differences, []);
  assert.deepEqual(alignReplays(undefined, b).differences, []);
  const missingCard = battle("generated-2", "Two");
  delete missingCard.combat.turns[0].actions[0].card;
  assert.deepEqual(assertAlignment(cursor([a.floors[0]]), cursor([missingCard])).differences, []);
});

test("distinguishes different enemy slots, room choices and outcomes", () => {
  const battle = (target_id, choice) => room(1, "combat", { kind: "combat", combat: { encounter: "Beasts", turns: [{
    number: 1, enemies: [{ id: "left", name: "Beast" }, { id: "right", name: "Beast" }],
    actions: [{ ...play("strike"), target_id }],
  }] }, decisions: [{ kind: "begin_combat" }, { kind: "event", event: "event", choice }] });
  const { timeline } = assertAlignment(cursor([battle("left", "leave")]), cursor([battle("right", "pay")]));
  assert.deepEqual(timeline.flatMap(({ differences }) => differences), ["Recorded target differs", "Room decision differs"]);
});
