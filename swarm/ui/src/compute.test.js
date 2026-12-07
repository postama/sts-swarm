import assert from "node:assert/strict";
import test from "node:test";
import { nextRunnableChunk } from "./compute.js";

function run(series, phase, width, ready = true) {
  return {
    modelBytes: ready && new Uint8Array(1),
    start: 0,
    state: {
      manifest: {
        id: `${series}:1:${phase}`, series_id: series, phase, width, workload: "campaign_self_play", simulations: 1, eval_runs: 0, character: "all", strategic_replay_rounds: 1, tactical_replay_rounds: 3,
        engine_version: "test", round: 1, chunk_count: 4,
      },
      lifecycle: { status: "active" },
      available: () => true,
    },
  };
}

test("ready series share slots and evaluation has priority within its series", () => {
  const narrow = run("a", "train", 16);
  const evaluation = run("a", "eval", 16);
  const wide = run("b", "train", 32);
  const pending = run("c", "eval", 48, false);
  const runs = new Map([narrow, evaluation, wide, pending].map((r) => [r.state.manifest.id, r]));
  const busy = new Map();
  const options = { engineVersion: "test", rank: 0, peers: 1, now: 0, elapsed: 0 };
  const scheduled = [];
  for (let slot = 0; slot < 4; slot++) {
    const job = nextRunnableChunk(runs, busy, options);
    busy.set(slot, job);
    scheduled.push([job.run.state.manifest, job.index]);
    options.lastSeries = job.run.state.manifest.series_id;
  }
  assert.deepEqual(scheduled.map(([m, index]) => [m.width, m.phase, index]),
    [[16, "eval", 0], [32, "train", 0], [16, "eval", 1], [32, "train", 1]]);
  busy.clear();
  options.lastSeries = "a";
  assert.equal(nextRunnableChunk(runs, busy, options).run, wide);
  evaluation.state.available = () => false;
  options.lastSeries = "b";
  assert.equal(nextRunnableChunk(runs, busy, options).run, narrow);
});

test("another peer's unclaimed chunks become eligible after the lease grace period", () => {
  const candidate = run("a", "eval", 16);
  candidate.state.available = (index) => index === 1;
  const runs = new Map([["a", candidate]]);
  const options = { engineVersion: "test", rank: 0, peers: 2, now: 0, elapsed: 3000 };
  assert.equal(nextRunnableChunk(runs, new Map(), options), undefined);
  assert.equal(nextRunnableChunk(runs, new Map(), { ...options, elapsed: 3001 }).index, 1);
});

test("a backed-off chunk leaves its slots available for other chunks and becomes eligible again", () => {
  const candidate = run("a", "train", 16);
  candidate.chunkRetryAt = new Map([[0, 20_000]]);
  const runs = new Map([[candidate.state.manifest.id, candidate]]);
  const options = { engineVersion: "test", rank: 0, peers: 1, now: 19_999, elapsed: 0 };
  assert.equal(nextRunnableChunk(runs, new Map(), options).index, 1);
  assert.equal(nextRunnableChunk(runs, new Map(), { ...options, now: 20_000 }).index, 0);
});
