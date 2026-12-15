import assert from "node:assert/strict";
import { readFile } from "node:fs/promises";
import test from "node:test";
import { compileModule } from "svelte/compiler";

const source = await readFile(new URL("./run_playback.svelte.js", import.meta.url), "utf8");
// Compile the same runes the client uses and resolve its runtime from this package.
const { js } = compileModule(source, { generate: "client" });
const code = js.code.replace("svelte/internal/client", import.meta.resolve("svelte/internal/client"))
  .replace("./replay_steps.js", import.meta.resolve("./replay_steps.js"));
const { RunPlayback } = await import(`data:text/javascript,${encodeURIComponent(code)}`);

const position = (cursor) => [cursor.activeFloorIndex, cursor.activeTurnIndex, cursor.activeActionIndex];
const event = { decisions: [{ label: "Offer" }, { label: "Leave" }] };
const combat = { combat: { turns: [
  { actions: [{ label: "Strike" }, { label: "End turn" }] },
  { actions: [] },
  { actions: [{ label: "Defend" }] },
] } };
const empty = { decisions: [] };

test("steps through decisions, combat turns, and empty floors in both directions", () => {
  const cursor = new RunPlayback();
  assert.deepEqual(position(cursor), [-1, -1, -1]);
  cursor.stepBack();
  cursor.stepForward();
  assert.deepEqual(position(cursor), [-1, -1, -1]);
  cursor.complete([event, combat, empty]);
  const positions = [[0, -1, 0], [0, -1, 1], [1, 0, 0], [1, 0, 1], [1, 1, -1], [1, 2, 0], [2, -1, -1]];
  for (const expected of positions) {
    assert.deepEqual(position(cursor), expected);
    cursor.stepForward();
  }
  assert.equal(cursor.canStepForward, false);
  for (const expected of positions.toReversed()) {
    assert.deepEqual(position(cursor), expected);
    cursor.stepBack();
  }
  assert.equal(cursor.canStepBack, false);
  assert.equal(cursor.activeAction.label, "Offer");
});

test("floor and turn jumps reset subordinate positions and an audited trace keeps the selection", () => {
  const cursor = new RunPlayback();
  cursor.complete([event, combat]);
  cursor.stepForward();
  assert.deepEqual(position(cursor), [0, -1, 1]);
  cursor.jumpToFloor(1);
  assert.deepEqual(position(cursor), [1, 0, 0]);
  cursor.jumpToTurn(2);
  assert.deepEqual(position(cursor), [1, 2, 0]);
  cursor.complete([event, { ...combat }, empty]);
  assert.equal(cursor.activeAction.label, "Defend");
  cursor.jumpToFloor(99);
  cursor.jumpToTurn(-1);
  assert.deepEqual(position(cursor), [1, 2, 0]);
  cursor.jumpToFloor(0);
  assert.deepEqual(position(cursor), [0, -1, 0]);
  cursor.complete([]);
  assert.deepEqual(position(cursor), [-1, -1, -1]);
  assert.equal(cursor.activeFloor, undefined);
});

test("places rewards after combat and records one aggregate enemy phase per turn", () => {
  const cursor = new RunPlayback();
  const actions = [{ kind: "end_turn" }, { kind: "reaction" }];
  cursor.complete([{
    decisions: [{ kind: "enter_room" }, { kind: "begin_combat" }, { kind: "reward" }],
    combat: { turns: [{ actions, enemy_before: { hp: 4 }, enemy_after: { hp: 2 } }, { actions: [] }] },
  }, empty]);
  assert.equal(cursor.activeAction.kind, "enter_room");
  assert.equal(cursor.length, 8);
  for (const expected of ["begin_combat", "end_turn", "reaction"]) {
    cursor.stepForward();
    assert.equal(cursor.activeAction.kind, expected);
  }
  cursor.stepForward();
  assert.equal(cursor.step.phase, "enemy");
  cursor.nextTurn();
  assert.deepEqual(position(cursor), [0, 1, -1]);
  cursor.previousTurn();
  assert.equal(cursor.activeAction.kind, "end_turn");
  cursor.finish();
  cursor.stepBack();
  assert.equal(cursor.activeAction.kind, "reward");
  cursor.restart();
  assert.equal(cursor.activeAction.kind, "enter_room");
  cursor.jumpToEncounter(0);
  assert.equal(cursor.activeAction.kind, "end_turn");
  cursor.jumpToAction(1);
  assert.equal(cursor.activeAction.kind, "reaction");
  cursor.nextTurn();
  cursor.nextTurn();
  assert.equal(cursor.activeAction.kind, "reward");
  cursor.nextTurn();
  assert.deepEqual(position(cursor), [1, -1, -1]);
});

test("crosses act boundaries and keeps repeated boss-room records distinct", () => {
  const cursor = new RunPlayback();
  const boss = { kind: "boss", act: 1, floor: 15, room: "boss", combat: { turns: [{ actions: [{ kind: "play" }] }] } };
  cursor.complete([boss, { ...boss }, { act: 2, floor: 1, kind: "event" }]);
  cursor.jumpToEncounter(1);
  assert.equal(cursor.activeFloorIndex, 1);
  assert.equal(cursor.activeAction.kind, "play");
  cursor.nextTurn();
  assert.equal(cursor.activeFloor.act, 2);
  cursor.stepBack();
  assert.equal(cursor.activeFloorIndex, 1);
  cursor.stepBack();
  assert.equal(cursor.activeFloorIndex, 0);
});

const clockSource = await readFile(new URL("./playback_clock.svelte.js", import.meta.url), "utf8");
const clockCode = compileModule(clockSource, { generate: "client" }).js.code
  .replace("svelte/internal/client", import.meta.resolve("svelte/internal/client"));
const { PlaybackClock } = await import(`data:text/javascript,${encodeURIComponent(clockCode)}`);

test("playback changes speed, pauses immediately, and cleans up at the end or when hidden", () => {
  const cursor = new RunPlayback();
  cursor.complete([event, empty]);
  const timers = new Map();
  let id = 0, hidden = false;
  const clock = new PlaybackClock(cursor, {
    schedule: (callback, delay) => {
      timers.set(++id, { callback, delay });
      return id;
    },
    cancel: (token) => timers.delete(token),
    hidden: () => hidden,
  });
  const fire = () => {
    const [token, timer] = [...timers][0];
    timers.delete(token);
    timer.callback();
  };
  clock.play();
  assert.equal(timers.get(1).delay, 1250);
  const canceled = timers.get(1).callback;
  clock.setSpeed(2);
  canceled();
  assert.equal(cursor.index, 0);
  assert.equal(timers.get(2).delay, 625);
  fire();
  assert.equal(cursor.index, 1);
  clock.pause();
  assert.equal(timers.size, 0);
  clock.play();
  hidden = true;
  fire();
  assert.equal(cursor.index, 1);
  assert.equal(clock.playing, false);
  hidden = false;
  clock.play();
  fire();
  assert.equal(cursor.index, 2);
  assert.equal(clock.playing, false);
  clock.play();
  assert.equal(timers.size, 0);
});
