import assert from "node:assert/strict";
import test from "node:test";
import { loadPairedReplays } from "./paired_replays.js";

const runs = [1, 2].map((round) => ({ manifest: { id: String(round) }, result: { chunk_index: 0 }, seed: 100 }));

test("drops stale successes and failures when the researcher changes seeds", async () => {
  const stale = [Promise.withResolvers(), Promise.withResolvers()];
  const current = new AbortController();
  const obsolete = new AbortController();
  const changes = [];
  const stages = [];
  const callbacks = [];
  const older = loadPairedReplays({ inspect: (id, _, seed, { onProgress }) => {
    const index = Number(id) - 1;
    callbacks[index] = onProgress;
    onProgress({ stage: index ? "queued" : "receiving" });
    return stale[index].promise;
  } }, runs, {
    signal: obsolete.signal, update: (...args) => changes.push(["stale", ...args]),
    progress: (side, { stage }) => stages.push([side, stage]),
  });
  obsolete.abort();
  await loadPairedReplays({ inspect: (_, chunk, seed) => ({ chunk, seed }) }, runs, {
    signal: current.signal, update: (side, { trace }) => changes.push([side, trace]),
  });
  callbacks[0]({ stage: "saving" });
  callbacks[1]({ stage: "requesting" });
  stale[0].resolve({ floors: [] });
  stale[1].reject(new Error("late failure"));
  await older;
  assert.deepEqual(stages, [[0, "receiving"], [1, "queued"]]);
  assert.deepEqual(changes, [[0, { chunk: 0, seed: 100 }], [1, { chunk: 0, seed: 100 }]]);
});

test("retains a good trace when the other record was pruned or is invalid", async () => {
  for (const [message, title] of [
    ["Outside the retained replay window.", "Replay record unavailable"],
    ["Experience SHA-256 mismatch.", "Recording verification failed"],
  ]) {
    const trace = { floors: [] };
    const changes = [];
    await loadPairedReplays({ inspect: (id) => {
      assert.equal(id, "2", "reuse the already loaded baseline trace");
      throw new Error(message);
    } }, runs, {
      signal: new AbortController().signal, reuse: [trace], update: (side, entry) => { changes[side] = entry; },
    });
    assert.equal(changes[0].trace, trace);
    assert.equal(changes[1].error.title, title);
  }
});
