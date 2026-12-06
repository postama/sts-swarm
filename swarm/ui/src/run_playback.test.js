import assert from "node:assert/strict";
import { readFile } from "node:fs/promises";
import test from "node:test";
import { compileModule } from "svelte/compiler";

const source = await readFile(new URL("./run_playback.svelte.js", import.meta.url), "utf8");
// Compile the same runes the client uses and resolve its runtime from this package.
const { js } = compileModule(source, { generate: "client" });
const code = js.code.replace("svelte/internal/client", import.meta.resolve("svelte/internal/client"));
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

test("floor and turn jumps reset subordinate positions and streamed floors keep their selection", () => {
  const cursor = new RunPlayback();
  cursor.appendFloor(event);
  cursor.stepForward();
  cursor.appendFloor(combat);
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
  cursor.reset();
  assert.deepEqual(position(cursor), [-1, -1, -1]);
  assert.equal(cursor.activeFloor, undefined);
});
