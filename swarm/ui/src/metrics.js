export const workloadNames = {
  combat: "Combat", run: "Campaign", tactical_self_play: "Tactical Self-Play",
};

export const short = (value) => value?.slice(0, 8) ?? "—";
export const rate = (peer) => peer.slotSimsPerSec.reduce((total, value) => total + value, 0);

const timeOrderedId = /^[0-9a-f]{8}-[0-9a-f]{4}-7[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/;
export const shortExperiment = (id) => timeOrderedId.test(id) ? id.slice(-8) : short(id);

export function experimentId(timestamp) {
  const timeHex = timestamp.toString(16).padStart(12, "0");
  const random = crypto.randomUUID();
  return `${timeHex.slice(0, 8)}-${timeHex.slice(8)}-7${random.slice(15)}`;
}

export function summary(results) {
  const total = { count: 0, wins: 0, losses: 0, truncated: 0, hp: 0, decisions: 0, act_ii: 0, act_iii: 0 };
  let floors = 0;
  let floorRuns = 0;
  for (const { summary } of results) {
    for (const key of Object.keys(total)) total[key] += summary[key];
    if (summary.total_floors != null) {
      floors += summary.total_floors;
      floorRuns += summary.count;
    }
  }
  return {
    ...total,
    ...(floorRuns ? { total_floors: floors, meanFloors: floors / floorRuns } : {}),
    win: total.count ? 100 * total.wins / total.count : null,
    meanHp: total.count ? total.hp / total.count : null,
  };
}

export function gameplayStats(total, workload) {
  const mean = (sum) => total.count ? sum / total.count : null;
  const decimal = (value) => value?.toFixed(1) ?? "—";
  const percent = (value) => value == null ? "—" : `${decimal(value)}%`;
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
  if (archivedTactical(manifest)) return "Archived";
  if (results.length === manifest.chunk_count) return "Complete";
  if (lifecycle.status === "paused") return "Paused";
  if (lifecycle.status === "canceled") return "Canceled";
  return peers.some(({ engineVersion }) => engineVersion === manifest.engine_version) ? "Active" : "Queued";
}

export const archivedTactical = (manifest) => manifest.workload === "tactical_self_play" && !manifest.round;

const colors = ["#55dfba", "#a5a0ff", "#f7b66d", "#73baff", "#fa96b7", "#d8d882"];
const color = (index) => colors[index % colors.length];
const time = new Intl.DateTimeFormat(undefined, { hour: "2-digit", minute: "2-digit", second: "2-digit" });

export const chartMetrics = {
  act_ii: { label: "Act II %", percent: true },
  act_iii: { label: "Act III %", percent: true },
  wins: { label: "Win %", percent: true },
  hp: { label: "Mean HP", percent: false },
  loss: { label: "Training loss", percent: false },
};

export const metricsFor = (workload, rounds = false) => workload === "run" ? ["act_ii", "act_iii", "wins", "hp"] :
  rounds && workload === "tactical_self_play" ? ["wins", "hp", "loss"] : ["wins", "hp"];

function metricValue(count, total, metric) {
  return count ? (chartMetrics[metric].percent ? 100 * total : total) / count : null;
}

function experimentSeries(metric, data) {
  return [{ id: metric, label: chartMetrics[metric].label, data, borderColor: color(0), backgroundColor: color(0) }];
}

export function progressData(experiments, workload, metric) {
  // Legacy IDs carry no creation time. Keep their replica order ahead of timestamped IDs.
  const runs = experiments.filter(({ manifest }) => manifest.workload === workload)
    .toSorted(({ manifest: a }, { manifest: b }) => {
      const aTime = timeOrderedId.test(a.series_id ?? a.id);
      const bTime = timeOrderedId.test(b.series_id ?? b.id);
      if (aTime && bTime) return (a.series_id ?? a.id).localeCompare(b.series_id ?? b.id) || a.round - b.round;
      return Number(aTime) - Number(bTime);
    });
  const labels = runs.map(({ manifest }, index) =>
    `${manifest.round ? "Round " + manifest.round : "#" + (index + 1)} · ${manifest.model_revision ? short(manifest.model_revision) : shortExperiment(manifest.id)}`);
  const totals = runs.map(({ results }) => summary(results));
  const series = experimentSeries(metric, runs.map(({ training }, index) =>
    metric === "loss" ? training?.epochs.at(-1)[0] ?? null :
      metricValue(totals[index].count, totals[index][metric], metric)));
  const details = runs.map(({ manifest, training }, index) => [
    `Experiment: ${manifest.id}`,
    `Workload: ${workloadNames[manifest.workload]}`,
    ...(manifest.model_revision ? [`Model: ${manifest.model_revision.slice(0, 32)}`, manifest.model_revision.slice(32)] : []),
    runProgress(manifest, totals[index].count),
    ...(training ? [`Training loss ${training.epochs.at(-1)[0].toFixed(4)}`] : []),
  ]);
  return { labels, series, details };
}

export function convergenceData(manifest, results, metric) {
  const chunks = results.toSorted((a, b) => a.chunk_index - b.chunk_index);
  let count = 0;
  let total = 0;
  const values = chunks.map(({ summary }) => {
    count += summary.count;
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
