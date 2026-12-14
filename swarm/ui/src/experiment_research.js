import { campaignCharacter } from "./entity_meta.js";
import { chartMetrics, latestEvaluation, summary } from "./metrics.js";

export function performanceReading(points, metric) {
  const latest = points.at(-1);
  if (!latest) return;
  const previous = points.at(-2);
  const loss = metric.endsWith("_loss");
  const percent = chartMetrics[metric].percent;
  const roundValue = (value) => Number(value.toFixed(loss ? 4 : 1));
  const format = (value) => `${value.toFixed(loss ? 4 : 1)}${percent ? "%" : ""}`;
  const delta = previous ? roundValue(roundValue(latest.y) - roundValue(previous.y)) : undefined;
  return { latest, previous, value: format(latest.y), previousValue: previous && format(previous.y), delta };
}

export function seriesResult(rounds) {
  const evaluation = latestEvaluation(rounds)?.evaluation;
  const training = rounds.findLast(({ run }) => run?.results.length)?.run;
  const entry = evaluation ?? training;
  if (!entry?.results.length) return;
  return { entry, ...summary(entry.results) };
}

export function runIdentity(manifest, result) {
  const seed = manifest.start_seed + result.chunk_index;
  const { wins, losses, truncated, count, total_floors } = result.summary;
  return {
    seed, manifest, result,
    character: campaignCharacter(manifest.character, seed),
    outcome: wins ? "Victory" : losses ? "Defeat" : truncated ? "Run capped" : "Completed",
    floors: count ? total_floors / count : null,
  };
}

function preferRun(candidate, current, direction = 1) {
  if (!current) return true;
  return (direction * (candidate.floors - current.floors) ||
    candidate.manifest.round - current.manifest.round ||
    Number(candidate.manifest.phase === "eval") - Number(current.manifest.phase === "eval") ||
    current.seed - candidate.seed) > 0;
}

export function highlightedRuns(rounds) {
  let furthest;
  let early;
  let winner;
  for (const { run, evaluation } of rounds) {
    for (const entry of [evaluation, run]) {
      if (!entry) continue;
      for (const result of entry.results) {
        const candidate = runIdentity(entry.manifest, result);
        if (!Number.isFinite(candidate.floors)) continue;
        if (preferRun(candidate, furthest)) furthest = candidate;
        if (candidate.outcome === "Victory" && preferRun(candidate, winner)) winner = candidate;
        if (candidate.outcome === "Defeat" && preferRun(candidate, early, -1)) early = candidate;
      }
    }
  }
  if (!furthest) return [];
  const best = { ...furthest, label: furthest.outcome === "Victory" ? "Winning run" : "Furthest run" };
  const second = winner && furthest.outcome !== "Victory" ? { ...winner, label: "Winning run" } :
    early && furthest.floors - early.floors >= 2 ? { ...early, label: "Early defeat" } : undefined;
  return second ? [best, second] : [best];
}

export function seriesWork({ rounds, row }, trainingManifestId) {
  const latest = rounds.at(-1);
  const { run, evaluation } = latest;
  const entry = evaluation ?? run;
  const phase = evaluation ? "Held-out evaluation" : row.status === "Awaiting eval" ? "Held-out evaluation" :
    row.status === "Training" || row.status === "Training error" ? "Model training" : "Training self-play";
  const status = row.status === "Active" || row.status === "Eval active" ? "Running" :
    row.status === "Eval queued" ? "Queued" : row.status === "Eval paused" ? "Paused" :
    row.status === "Eval canceled" ? "Canceled" : row.status;
  return {
    entry, phase, round: latest.round, status,
    completed: entry.results.length, total: entry.manifest.chunk_count,
    preparingEvaluation: !evaluation && row.status === "Awaiting eval",
    waitingForNext: row.status === "Queued" && !evaluation && Boolean(run?.training),
    trainingActive: row.status === "Training" && trainingManifestId === run?.manifest.id,
  };
}
