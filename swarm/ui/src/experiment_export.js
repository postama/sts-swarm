import { evalSeedText, formatElapsed, runStatus, summary, trainingLosses, workloadName } from "./metrics.js";

const percent = (part, total) => total ? 100 * part / total : null;
const decimal = (value, places = 1) => value?.toFixed(places) ?? "—";
const percentText = (value) => value == null ? "—" : `${decimal(value)}%`;

export function experimentExport(run, peers) {
  const { manifest, lifecycle, results, training, elapsedSeconds = null } = run;
  const chunks = results.toSorted((a, b) => a.chunk_index - b.chunk_index);
  const counts = new Map();
  for (const { peer_id } of chunks) counts.set(peer_id, (counts.get(peer_id) ?? 0) + 1);
  const metrics = summary(chunks);
  const [strategicLoss = null, tacticalLoss = null] = trainingLosses(training).map(([, loss]) => loss);
  return {
    manifest, lifecycle, status: runStatus(run, peers),
    aggregate: {
      ...metrics, chunksCompleted: chunks.length, chunksTotal: manifest.chunk_count,
      actIIPercent: percent(metrics.act_ii, metrics.count),
      actIIIPercent: percent(metrics.act_iii, metrics.count),
      combatWinPercent: percent(metrics.combat_wins, metrics.combats),
      strategicLoss, tacticalLoss, elapsedSeconds,
      simsPerSec: elapsedSeconds > 0 ? metrics.count / elapsedSeconds : null,
    },
    perPeer: [...counts].sort(([a], [b]) => a.localeCompare(b)).map(([peerId, chunks]) => ({ peerId, chunks })),
    chunks,
  };
}

export function experimentMarkdown({ manifest, aggregate, status, perPeer }) {
  const { id, start_seed: start, chunk_count: count, model_revision: model } = manifest;
  const end = start + (count - 1);
  const winRate = percentText(aggregate.win);
  const meanHp = decimal(aggregate.meanHp);
  return [
    `## ${workloadName} experiment`, "",
    `- Experiment ID: \`${id}\``,
    `- Seeds: ${start}–${end}`,
    `- Chunks completed: ${aggregate.chunksCompleted}/${aggregate.chunksTotal}`,
    ...(model ? [`- Model revision: \`${model}\``] : []),
    `- Status: ${status}`,
    `- Rollouts: ${aggregate.count}`,
    `- Win rate: ${winRate}`,
    `- Mean terminal HP: ${meanHp}`,
    `- Mean Floors: ${decimal(aggregate.meanFloors)}`,
    `- Act II %: ${percentText(aggregate.actIIPercent)}`,
    `- Act III %: ${percentText(aggregate.actIIIPercent)}`,
    `- Combat Win %: ${percentText(aggregate.combatWinPercent)}`,
    `- Mean Combat HP: ${decimal(aggregate.meanCombatHp)}`,
    `- Mean Deck Size: ${decimal(aggregate.meanDeckSize)}`,
    `- Strategic loss: ${decimal(aggregate.strategicLoss, 4)}`,
    `- Tactical loss: ${decimal(aggregate.tacticalLoss, 4)}`,
    `- Elapsed seconds: ${decimal(aggregate.elapsedSeconds)}`,
    `- Elapsed sims/s: ${aggregate.simsPerSec?.toPrecision(3) ?? "—"}`,
    "", "### Chunks per peer", "",
    ...(perPeer.length ? perPeer.map(({ peerId, chunks }) => `- \`${peerId}\`: ${chunks}`) : ["No results yet."]),
    "",
  ].join("\n");
}

export const comparisonColumns = [
  "Series", "Config", "Rounds / Runs", "Elapsed Time", "Held-out Eval", "Latest Loss", "Status",
];

export function comparisonCells(row) {
  const { config, evalMetrics } = row;
  const architecture = config.width == null ? "—" : [
    `${config.width}×${config.layers}×${config.heads}`,
    `lr ${config.learningRate} · ${config.simulations} sims`,
    evalSeedText(config.evalStartSeed, config.evalRuns),
  ];
  const evaluation = !evalMetrics ? "—" : [
    `Round ${row.evalRound}`,
    `Mean Floors ${decimal(evalMetrics.meanFloors)}`,
    `Act II ${percentText(evalMetrics.actIIPercent)} · Act III ${percentText(evalMetrics.actIIIPercent)}`,
    `Win ${percentText(evalMetrics.winPercent)}`,
  ];
  return [
    row.label, architecture,
    [`${row.roundsCompleted}/${row.roundsTotal} rounds`, `${row.runsCompleted}/${row.runsTotal ?? "—"} runs`],
    formatElapsed(row.elapsedSeconds), evaluation,
    row.losses.length ? row.losses.map(([label, loss]) => `${label} ${decimal(loss, 4)}`) : "—",
    row.status,
  ];
}

export const escapeMarkdown = (value) => value.replace(/[&<>]/g, (char) => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;" })[char])
    .replace(/[\\|`*_\[\]~]/g, "\\$&").replace(/\r?\n|\r/g, " ");

export function comparisonMarkdown({ ascension, rows }) {
  const tableRow = (cells) => `| ${cells.join(" | ")} |`;
  return [
    `## Experiment Comparison · ${workloadName} · Ascension ${ascension}`, "",
    tableRow(comparisonColumns), tableRow(comparisonColumns.map(() => "---")),
    ...rows.map((row) => {
      const cells = comparisonCells(row);
      cells[0] = [row.label, row.seriesId];
      return tableRow(cells.map((cell) => [cell].flat().map(escapeMarkdown).join("<br>")));
    }),
    "",
  ].join("\n");
}

export function comparisonJson(comparison) {
  return JSON.stringify(comparison, null, 2) + "\n";
}

export function downloadJson(filename, json) {
  const href = URL.createObjectURL(new Blob([json], { type: "application/json" }));
  const link = document.createElement("a");
  link.href = href;
  link.download = filename;
  link.click();
  setTimeout(() => URL.revokeObjectURL(href), 1000);
}
