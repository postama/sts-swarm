import assert from "node:assert/strict";
import test from "node:test";
import { needsModelBytes, obsoleteBlobs } from "./blob_retention.js";

test("only unfinished or untrained rounds retain their input model in memory", () => {
  const round = run("a", 1, { trained: false });
  round.state.lifecycle = { status: "active" };
  round.state.manifest.phase = "train";
  assert.equal(needsModelBytes(round), true);

  round.end = 0;
  assert.equal(needsModelBytes(round), true);
  round.state.training = {};
  assert.equal(needsModelBytes(round), false);
  round.state.manifest.phase = "eval";
  round.state.training = undefined;
  assert.equal(needsModelBytes(round), false);

  round.end = undefined;
  round.state.lifecycle.status = "paused";
  assert.equal(needsModelBytes(round), true);
  round.state.lifecycle.status = "canceled";
  assert.equal(needsModelBytes(round), false);
});

function run(series_id, round, { input, output, digests, trained = true, workload = "campaign_self_play" } = {}) {
  return {
    end: trained ? 1 : undefined,
    state: {
      manifest: { series_id, round, workload, model_revision: input ?? `${series_id}-model-${round - 1}` },
      training: trained ? {
        model_revision: output ?? `${series_id}-model-${round}`, analytics_revision: `${series_id}-analytics-${round}`,
      } : undefined,
      results: new Map((digests ?? [`${series_id}-experience-${round}`]).map((digest, i) => [i, { digest }])),
    },
  };
}

test("prunes trained history outside the replay window and keeps retained and shared blobs", () => {
  const runs = [
    run("a", 1, { digests: ["old", "shared", "a-analytics-1"] }),
    run("a", 2), run("a", 3), run("a", 4), run("a", 5),
    run("b", 1, { input: "a-model-1", digests: ["shared"], trained: false }),
    run("ended", 1),
  ];
  assert.deepEqual(obsoleteBlobs(runs, new Map([["a", 5], ["ended", 1]])).sort(), [
    "a-experience-2", "a-model-0", "old",
  ]);
  const [first] = runs;
  first.state.manifest.tactical_replay_rounds = 1;
  assert.deepEqual(obsoleteBlobs(runs, new Map([["a", 2]])).sort(), ["old"]);
});
