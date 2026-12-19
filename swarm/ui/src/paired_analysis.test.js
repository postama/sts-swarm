import assert from "node:assert/strict";
import test from "node:test";
import { analyzeReplayPairs } from "./paired_analysis.js";

const makePair = (seed) => {
  const run = (round) => ({ manifest: { id: String(round), round }, seed,
    result: { digest: `${seed}:${round}`, chunk_index: seed } });
  return { id: String(seed), seed, character: "ironclad", baseline: run(1), comparison: run(2) };
};

test("uses serial recorded playback with distinct coverage states and no model verification", async () => {
  const requested = [], statuses = [];
  let active = 0;
  const session = {
    replayAvailability: (digest) => digest !== "2:1",
    async inspect(id, _, seed, options) {
      assert.equal(active++, 0);
      assert.equal(options.mode, undefined);
      assert.equal(options.kind, "analysis");
      await Promise.resolve();
      active--;
      requested.push([id, seed]);
      if (seed === 3) throw new Error("No peers");
      if (seed === 4) throw new Error("Experience SHA-256 mismatch");
      return { floors: [] };
    },
  };
  await analyzeReplayPairs(session, [1, 2, 3, 4].map(makePair), {
    signal: new AbortController().signal,
    record(pair, status) { statuses.push([pair.seed, status]); },
  });
  assert.deepEqual(statuses, [[1, "analyzed"], [2, "outside"], [3, "unavailable"], [4, "failed"]]);
  assert.deepEqual(requested, [["1", 1], ["2", 1], ["1", 3], ["1", 4]]);
});

test("discards stale work after cancellation during the first replay", async () => {
  const controller = new AbortController();
  const session = {
    replayAvailability: () => true,
    async inspect(id) {
      assert.equal(id, "1");
      controller.abort();
      return { floors: [] };
    },
  };
  await analyzeReplayPairs(session, [1, 2].map(makePair), {
    signal: controller.signal, record() { assert.fail("Stale observation"); },
  });
});
