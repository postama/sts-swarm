export const workloadNames = {
  combat: "Combat", run: "Campaign", tactical_self_play: "Tactical self-play",
};

export const short = (value) => value?.slice(0, 8) ?? "—";
export const rate = (peer) => peer.slotSimsPerSec.reduce((total, value) => total + value, 0);

export function summary(results) {
  const total = { count: 0, wins: 0, losses: 0, truncated: 0, hp: 0, decisions: 0, act_ii: 0, act_iii: 0 };
  for (const { summary } of results) {
    for (const key of Object.keys(total)) total[key] += summary[key];
  }
  return {
    ...total,
    win: total.count ? 100 * total.wins / total.count : null,
    meanHp: total.count ? total.hp / total.count : null,
  };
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

export function progressData(experiments) {
  const points = experiments.flatMap(({ manifest, results, observed }) => results.map((result) => ({
    id: manifest.id, result, at: observed.get(result.chunk_index),
  }))).sort((a, b) => a.at - b.at);
  const series = experiments.flatMap(({ manifest, results }, index) => {
    if (!results.length) return [];
    const name = `${workloadNames[manifest.workload]} ${short(manifest.id)}${manifest.model_revision ? ` · ${short(manifest.model_revision)}` : ""}`;
    const totals = { count: 0, wins: 0, hp: 0 };
    const win = [];
    const hp = [];
    for (const { id, result } of points) {
      if (id !== manifest.id) {
        win.push(null);
        hp.push(null);
        continue;
      }
      for (const key of Object.keys(totals)) totals[key] += result.summary[key];
      win.push(100 * totals.wins / totals.count);
      hp.push(totals.hp / totals.count);
    }
    return [
      { id: `${manifest.id}/win`, label: `${name} win %`, data: win, yAxisID: "win",
        borderColor: color(index), backgroundColor: color(index) },
      { id: `${manifest.id}/hp`, label: `${name} HP`, data: hp, yAxisID: "hp",
        borderColor: color(index), backgroundColor: color(index), borderDash: [5, 4] },
    ];
  });
  return { labels: points.map(({ at }) => time.format(at)), series };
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
