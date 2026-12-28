import { characterBadges } from "./entity_meta.js";
import { buildProvenance } from "./provenance.js";

export const workloadName = "Full-Run Self-Play";

export const short = (value) => value?.slice(0, 8) ?? "—";
export const rate = (peer) => peer.slotSimsPerSec.reduce((total, value) => total + value, 0);
export const formatThroughput = (value) => value.toFixed(value > 0 && value < 0.1 ? 2 : 1);

const timeOrderedId = /^[0-9a-f]{8}-[0-9a-f]{4}-7[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/;
export const shortExperiment = (id) => timeOrderedId.test(id) ? id.slice(-8) : short(id);

export function experimentId(timestamp) {
  const timeHex = timestamp.toString(16).padStart(12, "0");
  const random = crypto.randomUUID();
  return `${timeHex.slice(0, 8)}-${timeHex.slice(8)}-7${random.slice(15)}`;
}

export function summary(results) {
  const total = {
    count: 0, wins: 0, losses: 0, truncated: 0, hp: 0, decisions: 0, act_ii: 0, act_iii: 0,
    combats: 0, combat_wins: 0, combat_hp: 0, combat_deck_size: 0, card_claims: 0, card_skips: 0, total_floors: 0,
  };
  for (const { summary } of results) {
    for (const key of Object.keys(total)) total[key] += summary[key];
  }
  const cardOffers = total.card_claims + total.card_skips;
  return {
    ...total,
    meanCombatHp: total.combats ? total.combat_hp / total.combats : null,
    meanDeckSize: total.combats ? total.combat_deck_size / total.combats : null,
    cardClaimRate: cardOffers ? total.card_claims / cardOffers : null,
    meanFloors: total.count ? total.total_floors / total.count : null,
    win: total.count ? 100 * total.wins / total.count : null,
    meanHp: total.count ? total.hp / total.count : null,
  };
}

export function gameplayStats(total) {
  const mean = (sum) => total.count ? sum / total.count : null;
  const decimal = (value) => value?.toFixed(1) ?? "—";
  const percent = (value) => value == null ? "—" : `${decimal(value)}%`;
  return [
    ["Mean Floors", decimal(total.meanFloors)],
    ["Act II %", percent(mean(100 * total.act_ii))],
    ["Act III %", percent(mean(100 * total.act_iii))],
    ["Win %", percent(total.win)],
    ["Mean Combat HP", decimal(total.meanCombatHp)],
    ["Mean Deck Size", decimal(total.meanDeckSize)],
  ];
}

export function seedLabel(manifest, index) {
  return `Seed ${manifest.start_seed + index}`;
}

export function runProgress(manifest, completed) {
  return `${completed} / ${manifest.chunk_count} runs`;
}

export function runStatus({ manifest, lifecycle, results }, peers) {
  if (results.length === manifest.chunk_count) return "Complete";
  if (lifecycle.status === "paused") return "Paused";
  if (lifecycle.status === "canceled") return "Canceled";
  return peers.some(({ engineVersion }) => engineVersion === manifest.engine_version) ? "Active" : "Queued";
}

const statusTones = {
  Active: "emerald", Complete: "emerald", Live: "emerald",
  Paused: "amber", Queued: "amber", Training: "amber", "Awaiting eval": "amber",
  Canceled: "rose", "Training error": "rose", Offline: "rose", Eval: "indigo",
  "Eval active": "indigo", "Eval queued": "amber", "Eval paused": "amber", "Eval canceled": "rose",
};

export const statusTone = (status) => statusTones[status] ?? "slate";

const colors = Array.from({ length: 6 }, (_, index) => `var(--chart-${index + 1})`);
const color = (index) => colors[index % colors.length];
const time = new Intl.DateTimeFormat(undefined, { hour: "2-digit", minute: "2-digit", second: "2-digit" });

export const chartMetrics = {
  act_ii: { label: "Act II %", percent: true },
  act_iii: { label: "Act III %", percent: true },
  wins: { label: "Win %", percent: true },
  total_floors: { label: "Mean Floors", percent: false },
  combat_hp: { label: "Mean Combat HP", percent: false, denominator: "combats" },
  combat_deck_size: { label: "Mean Deck Size", percent: false, denominator: "combats" },
  strategic_loss: { label: "Strategic loss", percent: false },
  tactical_loss: { label: "Tactical loss", percent: false },
};

export function metricsFor(rounds = false) {
  return ["total_floors", "act_ii", "act_iii", "wins", "combat_hp", "combat_deck_size",
    ...(rounds ? ["strategic_loss", "tactical_loss"] : [])];
}

export function trainingLosses(training) {
  if (!training) return [];
  return [
    ["Strategic loss", training.strategic_epochs.at(-1)?.[0] ?? null],
    ["Tactical loss", training.epochs.at(-1)[0]],
  ];
}

function metricValue(count, total, metric) {
  return count ? (chartMetrics[metric].percent ? 100 * total : total) / count : null;
}

function experimentSeries(metric, data) {
  return [{ id: metric, label: chartMetrics[metric].label, data, borderColor: color(0), backgroundColor: color(0) }];
}

const ascensionOf = (manifest) => manifest.ascension;

export function ascensionsFor(experiments) {
  const launches = experiments.filter(({ manifest }) =>
    manifest.round === 1 && manifest.phase !== "eval");
  const launchedAt = ({ manifest }) => {
    const id = manifest.series_id;
    return timeOrderedId.test(id) ? parseInt(id.slice(0, 13).replace("-", ""), 16) : manifest.created_at;
  };
  const levels = launches.toReversed().sort((a, b) => launchedAt(b) - launchedAt(a))
    .map(({ manifest }) => ascensionOf(manifest));
  // A peer can receive later rounds before it receives the launch.
  return [...new Set([...levels, ...experiments.map(({ manifest }) => ascensionOf(manifest))])];
}

export function filterExperiments(experiments, ascension) {
  return experiments.filter(({ manifest }) => ascensionOf(manifest) === ascension);
}

const runCount = (run) => run.results.reduce((count, { summary }) => count + summary.count, 0);
const plannedRuns = (manifest) => manifest.chunk_count;
const isComplete = ({ manifest, results }) => results.length === manifest.chunk_count;
const hasEval = (round) => round?.evaluation && isComplete(round.evaluation);
export const latestEvaluation = (rounds) => rounds.findLast(hasEval);

export function seriesLifecycleRuns(rounds) {
  return rounds.flatMap(({ run, evaluation }) => [run, evaluation]).filter((run) =>
    run && !isComplete(run) && run.lifecycle.status !== "canceled");
}

export function groupSeries(experiments) {
  const groups = new Map();
  const finals = new Map();
  for (const run of experiments) {
    const { series_id, round, phase, eval_panel, eval_role } = run.manifest;
    if (phase === "eval" && eval_panel === "final") {
      if (!finals.has(series_id)) finals.set(series_id, { baseline: null, candidate: null });
      if (eval_role === "baseline" || eval_role === "candidate") finals.get(series_id)[eval_role] = run;
      continue;
    }
    if (!groups.has(series_id)) groups.set(series_id, new Map());
    const rounds = groups.get(series_id);
    if (!rounds.has(round)) rounds.set(round, { round });
    rounds.get(round)[phase === "eval" ? "evaluation" : "run"] = run;
  }
  const grouped = [...groups].map(([id, entries]) => {
    const rounds = [...entries.values()].sort((a, b) => a.round - b.round);
    const latest = rounds.at(-1);
    const manifest = (latest.run ?? latest.evaluation).manifest;
    let runs = 0;
    let next = 1;
    let elapsedSeconds = 0;
    for (const round of rounds) {
      runs += round.run ? runCount(round.run) : 0;
      round.runs = runs;
      round.hasPriorRuns = round.round === next;
      if (round.hasPriorRuns && round.run && isComplete(round.run)) next++;
      const start = round.run?.manifest.created_at;
      const completed = round.run?.training?.completed_at;
      elapsedSeconds = round.hasPriorRuns && elapsedSeconds != null && start != null && completed != null
        ? elapsedSeconds + Math.max(0, completed - start) / 1000 : null;
      round.elapsedSeconds = elapsedSeconds;
    }
    const finalEvaluations = finals.get(id) ?? { baseline: null, candidate: null };
    return { id, manifest, rounds, finalEvaluations, title: seriesTitle(manifest) };
  });
  const counts = new Map();
  for (const { title } of grouped) counts.set(title, (counts.get(title) ?? 0) + 1);
  return grouped.map((group) => ({
    ...group, label: counts.get(group.title) > 1 ? `${group.title} · ${shortExperiment(group.id)}` : group.title,
  }));
}

export function evalPanelLabel(manifest) {
  if (manifest?.phase !== "eval") return "Training self-play";
  if (manifest.eval_panel === "final") {
    return manifest.eval_role === "baseline"
      ? "Final held-out evaluation (Baseline)"
      : "Final held-out evaluation (Candidate)";
  }
  return "Development held-out evaluation";
}

export function evalAvailable(groups) {
  return groups.some(({ rounds }) => rounds.some((round) => round.run && round.hasPriorRuns && hasEval(round)));
}

export function seriesPreset({ character, ascension }) {
  const name = character === "all" ? "All characters" : characterBadges[character]?.name ?? "Full-run self-play";
  return `${name} · Ascension ${ascension ?? 0}`;
}

export function seriesTitle(manifest) {
  return manifest.label?.trim() || seriesPreset(manifest);
}

export function formatElapsed(seconds) {
  if (seconds == null) return "—";
  const format = (value) => Number(value.toFixed(1));
  if (seconds < 60) return `${format(seconds)} s`;
  if (seconds < 3600) return `${format(seconds / 60)} min`;
  return `${format(seconds / 3600)} h`;
}

export function evalSeedText(start, count) {
  if (!count) return "Eval off";
  return count === 1 ? `Eval seed ${start}` : `Eval seeds ${start}–${start + (count - 1)}`;
}

export function overlayData(groups, metric, source, axis) {
  return groups.map(({ id, manifest, rounds, label }, index) => {
    const tint = colors[index] ?? `hsl(${(index * 137.508) % 360} 62% var(--chart-extra-lightness))`;
    const data = rounds.flatMap((round) => {
      const { run, evaluation, runs, elapsedSeconds } = round;
      const x = axis === "elapsed" ? elapsedSeconds : runs;
      if (!run || !round.hasPriorRuns || x == null) return [];
      const losses = trainingLosses(run?.training);
      let y;
      let sampleCount;
      if (metric.endsWith("loss")) {
        if (source !== "training") return [];
        y = losses.find(([label]) => label === chartMetrics[metric].label)?.[1];
      } else {
        if (source === "eval" && !hasEval(round)) return [];
        const total = summary((source === "eval" ? evaluation : run)?.results ?? []);
        sampleCount = total.count;
        y = metricValue(total[chartMetrics[metric].denominator ?? "count"], total[metric], metric);
      }
      if (y == null) return [];
      return [{
        x, y, sampleCount, round: round.round, details: [
          `Round ${round.round} of ${manifest.rounds} · ${source === "eval" ? "Held-out evaluation" : "Training"}`,
          ...(sampleCount == null ? [] : [`${sampleCount} ${sampleCount === 1 ? "run" : "runs"} in this sample`]),
          `${runs} cumulative training runs · ${formatElapsed(elapsedSeconds)}`,
        ],
      }];
    });
    return { id, label, data, borderColor: tint, backgroundColor: tint };
  }).filter(({ data }) => data.length);
}

function seriesStatus(latest, evaluation, roundsCompleted, roundsTotal, peers) {
  if (!latest.run) return latest.evaluation.trainingError ? "Training error" : runStatus(latest.evaluation, peers);
  const run = latest.run;
  if (run.trainingError) return "Training error";
  if (run.lifecycle.status === "canceled") return "Canceled";
  if (!isComplete(run) || run.lifecycle.status === "paused") {
    return run.lifecycle.status === "paused" ? "Paused" : runStatus(run, peers);
  }
  if (!run.training) return "Training";
  if (run.manifest.eval_runs && !evaluation?.evaluation) return "Awaiting eval";
  if (evaluation?.evaluation?.lifecycle.status === "canceled") return "Eval canceled";
  if (evaluation?.evaluation && !hasEval(evaluation)) return `Eval ${runStatus(evaluation.evaluation, peers).toLowerCase()}`;
  return roundsCompleted === roundsTotal ? "Complete" : "Queued";
}

export function comparisonData(groups, ascension, peers, context = {}) {
  const experiments = context.experiments ?? groups.flatMap(({ rounds }) =>
    rounds.flatMap(({ run, evaluation }) => [run, evaluation].filter(Boolean)));
  const rows = groups.map(({ id, manifest, rounds, label }) => {
    const latest = rounds.at(-1);
    const latestRound = (latest.run ?? latest.evaluation).manifest.id;
    const latestTrain = rounds.findLast(({ run }) => run)?.run.manifest;
    const firstTrain = rounds.find(({ round, run }) => round === 1 && run)?.run.manifest;
    const trained = rounds.findLast(({ run }) => run?.training);
    const evalRound = manifest.eval_runs ? trained : undefined;
    const total = hasEval(evalRound) ? summary(evalRound.evaluation.results) : null;
    const roundsCompleted = rounds.filter(({ run }) => run?.training).length;
    const roundsTotal = manifest.rounds;
    const evalMetrics = total ? {
      winPercent: total.win,
      meanFloors: total.meanFloors,
      actIIPercent: metricValue(total.count, total.act_ii, "act_ii"),
      actIIIPercent: metricValue(total.count, total.act_iii, "act_iii"),
    } : null;
    return {
      seriesId: id, label, latestRound,
      config: {
        width: manifest.width ?? null, layers: manifest.layers ?? null, heads: manifest.heads ?? null,
        learningRate: manifest.learning_rate ?? null, simulations: manifest.simulations ?? null,
        evalRuns: manifest.eval_runs ?? 0, evalStartSeed: manifest.eval_runs ? manifest.eval_start_seed : null,
      },
      provenance: buildProvenance(firstTrain ?? latestTrain ?? manifest, { experiments, runtime: context.runtime, heldOutCoverage: context.heldOutCoverage }),
      roundsCompleted, roundsTotal, runsCompleted: latest.runs,
      runsTotal: latestTrain ? plannedRuns(latestTrain) * roundsTotal : null,
      elapsedSeconds: trained?.elapsedSeconds ?? null,
      evalRound: evalRound?.round ?? null, evalMetrics,
      losses: trainingLosses(trained?.run.training),
      status: seriesStatus(latest, evalRound, roundsCompleted, roundsTotal, peers),
    };
  });
  return { workload: "campaign_self_play", ascension, rows };
}

export function convergenceData(manifest, results, metric) {
  const chunks = results.toSorted((a, b) => a.chunk_index - b.chunk_index);
  let count = 0;
  let total = 0;
  const values = chunks.map(({ summary }) => {
    count += summary[chartMetrics[metric].denominator ?? "count"];
    total += summary[metric];
    return metricValue(count, total, metric);
  });
  return {
    labels: chunks.map(({ chunk_index }) => seedLabel(manifest, chunk_index)),
    series: experimentSeries(metric, values),
  };
}

export function throughputData(samples) {
  const ids = [...new Set(samples.flatMap(({ peers }) => Object.keys(peers)))];
  return {
    labels: samples.map(({ at }) => time.format(at)),
    series: [
      { id: "aggregate", label: "Aggregate", borderColor: "var(--text)", backgroundColor: "var(--text)",
        data: samples.map(({ aggregate }) => aggregate) },
      ...ids.map((id, index) => ({
        id, label: short(id), borderColor: color(index), backgroundColor: color(index),
        data: samples.map(({ peers }) => peers[id] ?? null),
      })),
    ],
  };
}
