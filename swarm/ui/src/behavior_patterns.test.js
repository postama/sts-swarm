import assert from "node:assert/strict";
import test from "node:test";
import { behaviorPatterns, pairObservations } from "./behavior_patterns.js";
import { alignReplays } from "./replay_alignment.js";
import { replaySteps } from "./replay_steps.js";

const pair = { id: "seed-1", seed: 1, character: "ironclad",
  baseline: { manifest: { round: 2 } }, comparison: { manifest: { round: 4 } } };
const floor = (kind, decisions, extra = {}) => ({ act: 1, floor: 6, kind, room: "6a", decisions, ...extra });
const trace = (...floors) => ({ floors });
const camp = (kind) => floor("campfire", [{ kind: "enter_room" }, { kind, card: { key: "Defend" } }]);
const fight = (outcome, entry, exit, extra = {}) => floor("combat", [{ kind: "enter_room" }, { kind: "finish_combat" }],
  { combat: { encounter: "Slime", outcome, turns: [{ number: 1, hand: [], actions: [] }] },
    before: { hp: entry }, after: { hp: exit }, ...extra });
const reward = (action, key, revealed = true) => ({ kind: "reward", action, revealed, reward: "normal",
  offered: [{ key }], selected: action === "claim" ? [{ key }] : [] });
const find = (findings, label) => findings.find(({ pattern }) => pattern === label);

test("counts unchanged opportunities and keeps repeated visits and distinct seed pairs", () => {
  const data = [trace(camp("rest"), camp("rest")), trace(camp("smith"), camp("smith"))];
  const aggregate = behaviorPatterns();
  aggregate.add(pairObservations(pair, data));
  aggregate.add(pairObservations({ ...pair, id: "seed-2", seed: 2 }, [trace(camp("rest")), trace(camp("smith"))]));
  aggregate.add(pairObservations({ ...pair, id: "seed-3" }, [trace(camp("rest")), trace(camp("rest"))]));
  const finding = find(aggregate.findings(), "Rest → Upgrade");
  assert.equal(finding.eligible, 4);
  assert.equal(finding.affected, 2);
  assert.equal(finding.examples.length, 3);
  assert.deepEqual(finding.examples.map(({ visits }) => visits), [[1, 1], [2, 2], [1, 1]]);
  const playbacks = data.map(({ floors }) => ({ floors, steps: replaySteps(floors) }));
  const { timeline } = alignReplays(...playbacks);
  for (const { position, baselineCursor, comparisonCursor } of finding.examples) {
    assert.deepEqual([baselineCursor, comparisonCursor], timeline[position].steps);
    assert.equal(playbacks[0].steps[baselineCursor].action.kind, "rest");
    assert.equal(playbacks[1].steps[comparisonCursor].action.kind, "smith");
  }
  assert.deepEqual(aggregate.opportunities().find(({ opportunity }) => opportunity === finding.opportunity), {
    category: "Decisions", context: finding.context, opportunity: finding.opportunity,
    eligible: 4, changed: 3, unchanged: 1, affectedSeeds: 2,
  });
  assert(find(pairObservations(pair, data.toReversed()), "Upgrade → Rest"));
  assert(pairObservations(pair, [data[0], data[0]]).every(({ pattern }) => !pattern));
});

test("distinguishes comparable reward choices, changed offers, and missing observations", () => {
  const observations = (a, b) => pairObservations(pair, [trace(floor("event", [a])), trace(floor("event", [b]))]);
  assert(find(observations(reward("claim", "Strike"), reward("skip", "Strike")), "Choose → Skip"));
  const different = observations(reward("claim", "Strike"), reward("skip", "Defend"));
  assert(find(different, "Different revealed offers"));
  assert(!different.some(({ category }) => category === "Decisions"));
  assert.deepEqual(observations(reward("claim", "Strike"), reward("skip", "Strike", false)), []);
  assert.deepEqual(observations(reward("claim", "Strike"), { kind: "finish_room" }), []);
});

test("distinguishes HP carried into the floor from net health change and requires complete outcomes", () => {
  const observations = (a, b) => pairObservations(pair, [trace(a), trace(b)]);
  const shifted = observations(fight("won", 7, 5), fight("won", 12, 10));
  assert(find(shifted, "Higher entry HP"));
  assert(find(shifted, "Higher exit HP"));
  assert(!find(shifted, "More HP retained across floor"));
  assert(find(observations(fight("won", 7, 5), fight("won", 12, 11)), "More HP retained across floor"));
  assert(find(observations(fight("won", 7, 5), fight("lost", 12, 0)), "Won → Lost"));
  assert(!observations(fight("capped", 7, 5), fight("lost", 12, 0)).some(({ category }) => category === "Outcomes"));
  assert(find(observations(fight("won", 7, 5), fight("won", 12, 11, { room: "6b" })), "Different destination"));
  assert.deepEqual(pairObservations(pair, [trace(fight("won", 7, 5)), trace()]), []);
});

test("counts equivalent offers in the observation denominator", () => {
  const recorded = (action, key) => trace(floor("event", [reward(action, key)]));
  const aggregate = behaviorPatterns();
  aggregate.add(pairObservations(pair, [recorded("claim", "Strike"), recorded("skip", "Defend")]));
  aggregate.add(pairObservations({ ...pair, id: "second" }, [recorded("claim", "Strike"), recorded("skip", "Strike")]));
  assert.equal(find(aggregate.findings(), "Different revealed offers").eligible, 2);
});

test("opening targets require compatible snapshots and unambiguous enemy identities", () => {
  const enemy = (id, name) => ({ id, name, hp: 5, block: 0 });
  const battle = (enemies, target) => trace(fight("won", 7, 5, {
    combat: { encounter: "Slime", outcome: "won", turns: [{
      number: 1, hand: [{ key: "Strike" }], die: 3, enemies,
      actions: [{ kind: "play", card: { key: "Strike" }, target_id: target }],
    }] },
  }));
  const a = enemy("a", "slime"), b = enemy("b", "cultist");
  assert(find(pairObservations(pair, [battle([a, b], "a"), battle([a, b], "b")]), "Different opening target"));
  const duplicate = [a, enemy("b", "slime")];
  assert(!find(pairObservations(pair, [battle(duplicate, "a"), battle(duplicate, "b")]), "Different opening target"));
  assert(!find(pairObservations(pair, [battle([a, b], "a"), battle([a, b], "missing")]), "Different opening target"));
});
