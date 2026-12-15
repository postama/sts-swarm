import { runIdentity } from "./experiment_research.js";
import { summary } from "./metrics.js";

export function completedEvaluation(entry) {
  if (!entry) return false;
  const { manifest: m, results } = entry;
  return m.workload === "campaign_self_play" && m.phase === "eval" && m.chunk_size === 1 &&
    Boolean(m.series_id && m.engine_version && m.character) && Number.isInteger(m.round) &&
    Number.isInteger(m.ascension) && Number.isSafeInteger(m.start_seed) &&
    m.eval_runs > 0 && m.eval_runs === m.chunk_count && m.start_seed === m.eval_start_seed &&
    results.length === m.chunk_count && new Set(results.map((r) => r.chunk_index)).size === m.chunk_count &&
    results.every(({ chunk_index: index, summary: stats }) =>
      Number.isInteger(index) && index >= 0 && index < m.chunk_count && stats.count === 1);
}

export function compatibleEvaluations(a, b) {
  if (!completedEvaluation(a) || !completedEvaluation(b)) return false;
  const x = a.manifest, y = b.manifest;
  return x.round !== y.round && ["series_id", "engine_version", "character", "ascension", "simulations",
    "eval_start_seed", "eval_runs"].every((key) => x[key] === y[key]);
}

export function evaluationRounds(rounds) {
  return rounds.map(({ evaluation }) => evaluation).filter(completedEvaluation)
    .sort((a, b) => a.manifest.round - b.manifest.round);
}

export function defaultEvaluationPair(entries, anchor) {
  if (anchor) {
    const partner = entries.findLast((entry) => compatibleEvaluations(entry, anchor));
    return partner && [anchor, partner].sort((a, b) => a.manifest.round - b.manifest.round);
  }
  for (const b of entries.toReversed()) {
    const a = entries.findLast((entry) => entry.manifest.round < b.manifest.round && compatibleEvaluations(entry, b));
    if (a) return [a, b];
  }
}

export function pairEvaluations(a, b) {
  if (!compatibleEvaluations(a, b)) return [];
  const key = (run) => JSON.stringify([run.seed, run.character]);
  const comparison = new Map(b.results.map((result) => {
    const run = runIdentity(b.manifest, result);
    return [key(run), run];
  }));
  return a.results.flatMap((result) => {
    const baseline = runIdentity(a.manifest, result);
    const id = key(baseline);
    const match = comparison.get(id);
    if (!match) return [];
    const delta = match.floors - baseline.floors;
    return [{ id, baseline, comparison: match, seed: baseline.seed, character: baseline.character, delta }];
  }).sort((x, y) => x.seed - y.seed);
}

export function pairedMetrics(pairs) {
  const totals = ["baseline", "comparison"].map((side) => summary(pairs.map((pair) => pair[side].result)));
  return [
    ["Mean floors cleared", (total) => total.meanFloors, ""],
    ["Win rate", (total) => total.win, "%"],
    ["Act II reach", (total) => total.count ? 100 * total.act_ii / total.count : null, "%"],
    ["Act III reach", (total) => total.count ? 100 * total.act_iii / total.count : null, "%"],
  ].map(([label, value, unit]) => {
    const [a, b] = totals.map(value);
    return { label, a, b, unit, delta: a == null || b == null ? null : b - a, deltaUnit: unit ? " pp" : "" };
  });
}

export function floorDistribution(pairs) {
  const counts = new Map();
  for (const { delta } of pairs) counts.set(delta, (counts.get(delta) ?? 0) + 1);
  return [...counts].sort(([a], [b]) => a - b).map(([delta, count]) => ({ delta, count }));
}
