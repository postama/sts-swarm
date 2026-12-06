export const workloadNames = {
  combat: "Combat", run: "Campaign", tactical_self_play: "Tactical Self-Play",
  campaign_self_play: "Full-Run Self-Play",
};

export const characterNames = {
  all: "All (4 characters)", ironclad: "Ironclad", silent: "Silent", defect: "Defect", watcher: "Watcher",
};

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
  const total = { count: 0, wins: 0, losses: 0, truncated: 0, hp: 0, decisions: 0, act_ii: 0, act_iii: 0 };
  const campaign = { combats: 0, combat_wins: 0, combat_hp: 0, combat_deck_size: 0, card_claims: 0, card_skips: 0 };
  let hasCampaign = false;
  let floors = 0;
  let floorRuns = 0;
  for (const { summary } of results) {
    for (const key of Object.keys(total)) total[key] += summary[key] ?? 0;
    if (summary.combats != null) {
      hasCampaign = true;
      for (const key of Object.keys(campaign)) campaign[key] += summary[key];
    }
    if (summary.total_floors != null) {
      floors += summary.total_floors;
      floorRuns += summary.count;
    }
  }
  const cardOffers = campaign.card_claims + campaign.card_skips;
  return {
    ...total,
    ...(hasCampaign ? {
      ...campaign,
      meanCombatHp: campaign.combats ? campaign.combat_hp / campaign.combats : null,
      meanDeckSize: campaign.combats ? campaign.combat_deck_size / campaign.combats : null,
      cardClaimRate: cardOffers ? campaign.card_claims / cardOffers : null,
    } : {}),
    ...(floorRuns ? { total_floors: floors, meanFloors: floors / floorRuns } : {}),
    win: total.count ? 100 * total.wins / total.count : null,
    meanHp: total.count ? total.hp / total.count : null,
  };
}

export function gameplayStats(total, workload) {
  const mean = (sum) => total.count ? sum / total.count : null;
  const decimal = (value) => value?.toFixed(1) ?? "—";
  const percent = (value) => value == null ? "—" : `${decimal(value)}%`;
  if (workload === "campaign_self_play") {
    return [
      ["Mean Floors", decimal(total.meanFloors)],
      ["Act II %", percent(mean(100 * total.act_ii))],
      ["Act III %", percent(mean(100 * total.act_iii))],
      ["Win %", percent(total.win)],
      ["Mean Combat HP", decimal(total.meanCombatHp)],
      ["Mean Deck Size", decimal(total.meanDeckSize)],
    ];
  }
  return [
    ["Win %", percent(total.win)],
    ["Mean HP", decimal(total.meanHp)],
    ...(workload === "run" ? [
      ["Mean Floors", decimal(total.meanFloors)],
      ["Act II %", percent(mean(100 * total.act_ii))],
      ["Act III %", percent(mean(100 * total.act_iii))],
    ] : [["Mean Decisions", decimal(mean(total.decisions))]]),
  ];
}

export function seedRange(manifest, index) {
  const start = manifest.start_seed + index * manifest.chunk_size;
  return manifest.chunk_size === 1 ? `Seed ${start}` : `Seeds ${start}–${start + (manifest.chunk_size - 1)}`;
}

export function runProgress(manifest, completed) {
  return `${completed} / ${manifest.chunk_count * manifest.chunk_size} runs`;
}

export function runStatus({ manifest, lifecycle, results }, peers) {
  if (results.length === manifest.chunk_count) return "Complete";
  if (lifecycle.status === "paused") return "Paused";
  if (lifecycle.status === "canceled") return "Canceled";
  return peers.some(({ engineVersion }) => engineVersion === manifest.engine_version) ? "Active" : "Queued";
}

const colors = ["#55dfba", "#a5a0ff", "#f7b66d", "#73baff", "#fa96b7", "#d8d882"];
const color = (index) => colors[index % colors.length];
const time = new Intl.DateTimeFormat(undefined, { hour: "2-digit", minute: "2-digit", second: "2-digit" });

export const chartMetrics = {
  act_ii: { label: "Act II %", percent: true },
  act_iii: { label: "Act III %", percent: true },
  wins: { label: "Win %", percent: true },
  hp: { label: "Mean HP", percent: false },
  loss: { label: "Training loss", percent: false },
  total_floors: { label: "Mean Floors", percent: false },
  combat_hp: { label: "Mean Combat HP", percent: false, denominator: "combats" },
  combat_deck_size: { label: "Mean Deck Size", percent: false, denominator: "combats" },
  strategic_loss: { label: "Strategic loss", percent: false },
  tactical_loss: { label: "Tactical loss", percent: false },
};

export function metricsFor(workload, rounds = false) {
  if (workload === "campaign_self_play") {
    return ["total_floors", "act_ii", "act_iii", "wins", "combat_hp", "combat_deck_size",
      ...(rounds ? ["strategic_loss", "tactical_loss"] : [])];
  }
  if (workload === "run") return ["act_ii", "act_iii", "wins", "hp"];
  return rounds && workload === "tactical_self_play" ? ["wins", "hp", "loss"] : ["wins", "hp"];
}

export function trainingLosses(training) {
  if (!training) return [];
  return training.strategic_epochs ? [
    ["Strategic loss", training.strategic_epochs.at(-1)?.[0] ?? null],
    ["Tactical loss", training.epochs.at(-1)[0]],
  ] : [["Training loss", training.epochs.at(-1)[0]]];
}

function metricValue(count, total, metric) {
  return count ? (chartMetrics[metric].percent ? 100 * total : total) / count : null;
}

function experimentSeries(metric, data) {
  return [{ id: metric, label: chartMetrics[metric].label, data, borderColor: color(0), backgroundColor: color(0) }];
}

export function progressData(experiments, workload, metric, ascension = 0) {
  // Legacy IDs carry no creation time. Keep their replica order ahead of timestamped IDs.
  const runs = filterExperiments(experiments, workload, ascension)
    .toSorted(({ manifest: a }, { manifest: b }) => {
      const aTime = timeOrderedId.test(a.id);
      const bTime = timeOrderedId.test(b.id);
      if (aTime && bTime) return a.id.localeCompare(b.id);
      return Number(aTime) - Number(bTime);
    });
  const labels = runs.map(({ manifest }, index) => `#${index + 1} · ${shortExperiment(manifest.id)}`);
  const totals = runs.map(({ results }) => summary(results));
  const series = experimentSeries(metric, totals.map((total) => metricValue(total.count, total[metric], metric)));
  const details = runs.map(({ manifest }, index) => [
    `Experiment: ${manifest.id}`,
    `Workload: ${workloadNames[manifest.workload]}`,
    runProgress(manifest, totals[index].count),
  ]);
  return { labels, series, details };
}

const ascensionOf = (manifest) => manifest.ascension ?? 0;

export function ascensionsFor(experiments, workload) {
  const launches = experiments.filter(({ manifest }) =>
    manifest.workload === workload && (manifest.round ?? 1) === 1 && manifest.phase !== "eval");
  const launchedAt = ({ manifest }) => {
    const id = manifest.series_id ?? manifest.id;
    return timeOrderedId.test(id) ? parseInt(id.slice(0, 13).replace("-", ""), 16) : manifest.created_at ?? 0;
  };
  const levels = launches.toReversed().sort((a, b) => launchedAt(b) - launchedAt(a))
    .map(({ manifest }) => ascensionOf(manifest));
  // A peer can receive later rounds before it receives the launch.
  return [...new Set([...levels, ...experiments.filter(({ manifest }) => manifest.workload === workload)
    .map(({ manifest }) => ascensionOf(manifest))])];
}

export function filterExperiments(experiments, workload, ascension) {
  return experiments.filter(({ manifest }) => manifest.workload === workload && ascensionOf(manifest) === ascension);
}

const runCount = (run) => run.results.reduce((count, { summary }) => count + summary.count, 0);
const plannedRuns = (manifest) => manifest.chunk_size * manifest.chunk_count;
const isComplete = ({ manifest, results }) => results.length === manifest.chunk_count;
const hasEval = (round) => round?.evaluation && isComplete(round.evaluation);

export function groupSeries(experiments) {
  const groups = new Map();
  for (const run of experiments) {
    const { id, series_id = id, round = 1, phase } = run.manifest;
    if (!groups.has(series_id)) groups.set(series_id, new Map());
    const rounds = groups.get(series_id);
    if (!rounds.has(round)) rounds.set(round, { round });
    rounds.get(round)[phase === "eval" ? "evaluation" : "run"] = run;
  }
  return [...groups].map(([id, entries]) => {
    const rounds = [...entries.values()].sort((a, b) => a.round - b.round);
    const manifest = (rounds.find(({ run }) => run)?.run ?? rounds[0].evaluation).manifest;
    const start = entries.get(1)?.run?.manifest.created_at;
    let runs = 0;
    let next = 1;
    for (const round of rounds) {
      runs += round.run ? runCount(round.run) : 0;
      round.runs = runs;
      round.hasPriorRuns = round.round === next;
      if (round.hasPriorRuns && round.run && isComplete(round.run)) next++;
      const completed = round.run?.training?.completed_at;
      round.elapsedSeconds = start != null && completed >= start ? (completed - start) / 1000 : null;
    }
    return { id, manifest, rounds };
  });
}

export function evalAvailable(groups) {
  return groups.some(({ rounds }) => rounds.some(hasEval));
}

function seriesLabel(id, manifest) {
  if (manifest.label) return manifest.label;
  return manifest.width == null ? shortExperiment(id) :
    `${manifest.width}×${manifest.layers}×${manifest.heads} · lr ${manifest.learning_rate} · ${shortExperiment(id)}`;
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
  return groups.map(({ id, manifest, rounds }, index) => {
    const label = seriesLabel(id, manifest);
    const tint = colors[index] ?? `hsl(${(index * 137.508) % 360} 75% 70%)`;
    const data = rounds.flatMap((round) => {
      const { run, evaluation, runs, elapsedSeconds } = round;
      const x = axis === "elapsed" ? elapsedSeconds : runs;
      if (!run || !round.hasPriorRuns || x == null) return [];
      const losses = trainingLosses(run?.training);
      let y;
      if (metric.endsWith("loss")) {
        if (source !== "training") return [];
        y = losses.find(([label]) => label === chartMetrics[metric].label)?.[1];
      } else {
        if (source === "eval" && !hasEval(round)) return [];
        const total = summary((source === "eval" ? evaluation : run)?.results ?? []);
        y = metricValue(total[chartMetrics[metric].denominator ?? "count"], total[metric], metric);
      }
      if (y == null) return [];
      return [{
        x, y, details: [
          `Round ${round.round}/${manifest.rounds} · A${ascensionOf(manifest)}`,
          `W${manifest.width}·D${manifest.layers}·H${manifest.heads} · lr ${manifest.learning_rate} · ${manifest.simulations} sims`,
          `${runs} cumulative training runs · ${formatElapsed(elapsedSeconds)}`,
          evalSeedText(manifest.eval_start_seed, manifest.eval_runs),
          ...(manifest.eval_runs ? [`Eval ${evaluation ? runCount(evaluation) : 0}/${manifest.eval_runs} runs`] : []),
          ...losses.map(([label, value]) => `${label} ${value?.toFixed(4) ?? "—"}`),
        ],
      }];
    });
    return { id, label, data, borderColor: tint, backgroundColor: tint };
  }).filter(({ data }) => data.length);
}

function seriesStatus(latest, evaluation, roundsCompleted, roundsTotal, peers) {
  if (!latest.run) return runStatus(latest.evaluation, peers);
  const run = latest.run;
  if (run.trainingError) return "Training error";
  if (run.lifecycle.status === "canceled") return "Canceled";
  if (!isComplete(run) || run.lifecycle.status === "paused") {
    return run.lifecycle.status === "paused" ? "Paused" : runStatus(run, peers);
  }
  if (run.manifest.round && !run.training) return "Training";
  if (evaluation && !hasEval(evaluation)) {
    return evaluation.evaluation ? `Eval ${runStatus(evaluation.evaluation, peers).toLowerCase()}` : "Awaiting eval";
  }
  return roundsCompleted === roundsTotal ? "Complete" : "Queued";
}

export function comparisonData(groups, workload, ascension, peers) {
  const rows = groups.map(({ id, manifest, rounds }) => {
    const latest = rounds.at(-1);
    const latestRound = (latest.run ?? latest.evaluation).manifest.id;
    const trained = rounds.findLast(({ run }) => run?.training);
    const evalRound = manifest.eval_runs ? trained : undefined;
    const total = hasEval(evalRound) ? summary(evalRound.evaluation.results) : null;
    const roundsCompleted = manifest.round ? rounds.filter(({ run }) => run?.training).length :
      Number(isComplete(latest.run));
    const roundsTotal = manifest.rounds ?? 1;
    const evalMetrics = total ? {
      winPercent: total.win,
      ...(workload === "campaign_self_play" ? {
        meanFloors: total.meanFloors ?? null,
        actIIPercent: metricValue(total.count, total.act_ii, "act_ii"),
        actIIIPercent: metricValue(total.count, total.act_iii, "act_iii"),
      } : { meanHp: total.meanHp }),
    } : null;
    return {
      seriesId: id, label: seriesLabel(id, manifest), latestRound,
      config: {
        width: manifest.width ?? null, layers: manifest.layers ?? null, heads: manifest.heads ?? null,
        learningRate: manifest.learning_rate ?? null, simulations: manifest.simulations ?? null,
        evalRuns: manifest.eval_runs ?? 0, evalStartSeed: manifest.eval_runs ? manifest.eval_start_seed : null,
      },
      roundsCompleted, roundsTotal, runsCompleted: latest.runs,
      runsTotal: manifest.phase === "eval" ? null : plannedRuns(manifest) * roundsTotal,
      elapsedSeconds: manifest.round ? trained?.elapsedSeconds ?? null : latest.run.elapsedSeconds ?? null,
      evalRound: evalRound?.round ?? null, evalMetrics,
      losses: trainingLosses(trained?.run.training),
      status: seriesStatus(latest, evalRound, roundsCompleted, roundsTotal, peers),
    };
  });
  return { workload, ascension, rows };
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
    labels: chunks.map(({ chunk_index }) => seedRange(manifest, chunk_index)),
    series: experimentSeries(metric, values),
  };
}

export function throughputData(samples) {
  const ids = [...new Set(samples.flatMap(({ peers }) => Object.keys(peers)))];
  return {
    labels: samples.map(({ at }) => time.format(at)),
    series: [
      { id: "aggregate", label: "Aggregate", borderColor: "#eef2f9", backgroundColor: "#eef2f9",
        data: samples.map(({ aggregate }) => aggregate) },
      ...ids.map((id, index) => ({
        id, label: short(id), borderColor: color(index), backgroundColor: color(index),
        data: samples.map(({ peers }) => peers[id] ?? null),
      })),
    ],
  };
}
