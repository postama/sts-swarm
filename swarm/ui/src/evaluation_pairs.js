import { campaignCharacters } from "../../web/protocol.mjs";
import { characterBadges } from "./entity_meta.js";
import { runIdentity } from "./experiment_research.js";
import { shortExperiment, summary } from "./metrics.js";

const lanczosCoefficients = [
  0.9999999999998099, 676.5203681218851, -1259.1392167224028,
  771.3234287776531, -176.6150291621406, 12.507343278686905,
  -0.13857109526572012, 9.984369578019572e-6, 1.5056327351493116e-7,
];

function logGamma(z) {
  if (z < 0.5) return Math.log(Math.PI / Math.sin(Math.PI * z)) - logGamma(1 - z);
  const shifted = z - 1;
  let sum = lanczosCoefficients[0];
  for (let i = 1; i < lanczosCoefficients.length; i++) sum += lanczosCoefficients[i] / (shifted + i);
  const t = shifted + 7.5;
  return 0.5 * Math.log(2 * Math.PI) + (shifted + 0.5) * Math.log(t) - t + Math.log(sum);
}

function betaContinuedFraction(x, a, b) {
  const tiny = 1e-30;
  const eps = 3e-12;
  const qab = a + b;
  const qap = a + 1;
  const qam = a - 1;
  let c = 1;
  let d = 1 - qab * x / qap;
  if (Math.abs(d) < tiny) d = tiny;
  d = 1 / d;
  let h = d;
  for (let m = 1; m <= 200; m++) {
    const m2 = 2 * m;
    let aa = m * (b - m) * x / ((qam + m2) * (a + m2));
    d = 1 + aa * d;
    if (Math.abs(d) < tiny) d = tiny;
    c = 1 + aa / c;
    if (Math.abs(c) < tiny) c = tiny;
    d = 1 / d;
    h *= d * c;
    aa = -(a + m) * (qab + m) * x / ((a + m2) * (qap + m2));
    d = 1 + aa * d;
    if (Math.abs(d) < tiny) d = tiny;
    c = 1 + aa / c;
    if (Math.abs(c) < tiny) c = tiny;
    d = 1 / d;
    const delta = d * c;
    h *= delta;
    if (Math.abs(delta - 1) < eps) break;
  }
  return h;
}

function regularizedIncompleteBeta(x, a, b) {
  if (x <= 0) return 0;
  if (x >= 1) return 1;
  const bt = Math.exp(logGamma(a + b) - logGamma(a) - logGamma(b) + a * Math.log(x) + b * Math.log(1 - x));
  if (x < (a + 1) / (a + b + 2)) return bt * betaContinuedFraction(x, a, b) / a;
  return 1 - bt * betaContinuedFraction(1 - x, b, a) / b;
}

export function studentTCritical95(df) {
  if (!Number.isInteger(df) || df < 1) return null;
  const alpha = 0.05;
  let low = 0;
  let high = 1;
  for (let i = 0; i < 64; i++) {
    const mid = 0.5 * (low + high);
    if (regularizedIncompleteBeta(mid, df / 2, 0.5) < alpha) low = mid;
    else high = mid;
  }
  const x = 0.5 * (low + high);
  return Math.sqrt(df * (1 - x) / x);
}

const cleanZero = (value) => value === 0 ? 0 : value;

export const pairedIntervalMethod = {
  name: "paired_student_t",
  label: "Two-sided 95% paired Student-t confidence interval",
  confidenceLevel: 0.95,
  minimumPairs: 2,
  formula: "mean(delta) +/- t_{0.975, n-1} * sd(delta) / sqrt(n), where delta = comparison.floors - baseline.floors",
  assumptions: [
    "Matched seeds are independent draws from the held-out seed and character population.",
    "The sampling distribution of the mean paired floor difference is approximately normal (exact for normal differences; approximate for discrete or skewed floor counts, especially at small n).",
    "No confidence interval is reported when fewer than 2 matched pairs are available (df = n - 1 < 1).",
  ],
  capHandling: "Capped runs are included in the paired floor mean and confidence interval using their recorded floors at truncation (right-censored lower bound; not excluded or imputed).",
};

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
  const xPanel = x.eval_panel ?? "development";
  const yPanel = y.eval_panel ?? "development";
  if (xPanel !== yPanel) return false;
  const shared = ["series_id", "engine_version", "character", "ascension", "simulations",
    "eval_start_seed", "eval_runs"];
  if (xPanel === "final") {
    return x.eval_role !== y.eval_role &&
      [...shared, "width", "layers", "heads"].every((key) => x[key] === y[key]);
  }
  return x.round !== y.round && shared.every((key) => x[key] === y[key]);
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

const isCapped = (run) => Boolean(run.result.summary.truncated);

export function summarizeFloorPairs(pairs) {
  const n = pairs.length;
  let baselineSum = 0;
  let comparisonSum = 0;
  let deltaSum = 0;
  let baselineCapped = 0;
  let comparisonCapped = 0;
  let eitherCapped = 0;
  let bothCapped = 0;
  let improved = 0;
  let unchanged = 0;
  let regressed = 0;

  for (const pair of pairs) {
    baselineSum += pair.baseline.floors;
    comparisonSum += pair.comparison.floors;
    deltaSum += pair.delta;
    const baseCap = isCapped(pair.baseline);
    const compCap = isCapped(pair.comparison);
    if (baseCap) baselineCapped++;
    if (compCap) comparisonCapped++;
    if (baseCap || compCap) eitherCapped++;
    if (baseCap && compCap) bothCapped++;
    if (pair.delta > 0) improved++;
    else if (pair.delta < 0) regressed++;
    else unchanged++;
  }

  const baselineMeanFloors = n ? baselineSum / n : null;
  const comparisonMeanFloors = n ? comparisonSum / n : null;
  const meanDelta = n ? cleanZero(deltaSum / n) : null;

  let sampleSd = null;
  let standardError = null;
  let degreesOfFreedom = null;
  let criticalValue = null;
  let marginOfError = null;
  let confidenceInterval = {
    level: pairedIntervalMethod.confidenceLevel,
    lower: null,
    upper: null,
    available: false,
    reason: `Requires at least ${pairedIntervalMethod.minimumPairs} matched pairs.`,
  };

  if (n >= pairedIntervalMethod.minimumPairs) {
    let sumSq = 0;
    for (const pair of pairs) {
      const diff = pair.delta - meanDelta;
      sumSq += diff * diff;
    }
    degreesOfFreedom = n - 1;
    sampleSd = Math.sqrt(sumSq / degreesOfFreedom);
    standardError = sampleSd / Math.sqrt(n);
    criticalValue = studentTCritical95(degreesOfFreedom);
    marginOfError = criticalValue * standardError;
    confidenceInterval = {
      level: pairedIntervalMethod.confidenceLevel,
      lower: cleanZero(meanDelta - marginOfError),
      upper: cleanZero(meanDelta + marginOfError),
      available: true,
      reason: null,
    };
  }

  return {
    pairs: n,
    baselineMeanFloors,
    comparisonMeanFloors,
    meanDelta,
    sampleSd,
    standardError,
    degreesOfFreedom,
    criticalValue,
    marginOfError,
    confidenceInterval,
    caps: {
      baseline: baselineCapped,
      comparison: comparisonCapped,
      either: eitherCapped,
      both: bothCapped,
    },
    improved,
    unchanged,
    regressed,
  };
}

function characterOrder(a, b) {
  const indexA = campaignCharacters.indexOf(a);
  const indexB = campaignCharacters.indexOf(b);
  if (indexA !== -1 && indexB !== -1) return indexA - indexB;
  if (indexA !== -1) return -1;
  if (indexB !== -1) return 1;
  return a.localeCompare(b);
}

export function pairedEvaluationReport(baselineEntry, comparisonEntry, options = {}) {
  const pairs = pairEvaluations(baselineEntry, comparisonEntry);
  const byCharacterGroups = new Map();
  for (const pair of pairs) {
    let list = byCharacterGroups.get(pair.character);
    if (!list) {
      list = [];
      byCharacterGroups.set(pair.character, list);
    }
    list.push(pair);
  }
  const byCharacter = [...byCharacterGroups.entries()]
    .sort(([a], [b]) => characterOrder(a, b))
    .map(([character, charPairs]) => ({ character, ...summarizeFloorPairs(charPairs) }));

  const baseManifest = baselineEntry?.manifest ?? null;
  const compManifest = comparisonEntry?.manifest ?? null;
  const isFinal = baseManifest?.eval_panel === "final" && compManifest?.eval_panel === "final";
  const panel = isFinal ? "final" : "development";
  const finalPanel = options.finalPanel ?? null;

  const finalMetadata = isFinal ? {
    panelSettings: {
      start_seed: baseManifest.eval_start_seed,
      end_seed: baseManifest.eval_start_seed + baseManifest.eval_runs - 1,
      eval_runs: baseManifest.eval_runs,
      simulations: baseManifest.simulations,
      character: baseManifest.character,
      ascension: baseManifest.ascension,
      width: baseManifest.width ?? null,
      layers: baseManifest.layers ?? null,
      heads: baseManifest.heads ?? null,
      engine_version: baseManifest.engine_version,
    },
    checkpoints: {
      baseline: {
        manifest_id: baseManifest.id,
        model_revision: baseManifest.model_revision ?? null,
        label: finalPanel?.comparison?.baseline?.label ?? `Baseline (${baseManifest.model_revision?.slice(0, 8) ?? "?"})`,
        series_id: finalPanel?.comparison?.baseline?.series_id ?? baseManifest.series_id,
        round: finalPanel?.comparison?.baseline?.round ?? null,
        source: finalPanel?.comparison?.baseline?.source ?? "unknown",
      },
      candidate: {
        manifest_id: compManifest.id,
        model_revision: compManifest.model_revision ?? null,
        label: finalPanel?.comparison?.candidate?.label ?? `Candidate (${compManifest.model_revision?.slice(0, 8) ?? "?"})`,
        series_id: finalPanel?.comparison?.candidate?.series_id ?? compManifest.series_id,
        round: finalPanel?.comparison?.candidate?.round ?? null,
        source: finalPanel?.comparison?.candidate?.source ?? "unknown",
      },
    },
    ancestry: options.ancestry ?? finalPanel?.comparison?.ancestry ?? { status: "unknown", complete: false },
    reservedAt: finalPanel?.reserved_at ?? null,
    frozenAt: finalPanel?.comparison?.frozen_at ?? null,
  } : {};

  return {
    version: 1,
    panel,
    ...finalMetadata,
    method: {
      ...pairedIntervalMethod,
      assumptions: [...pairedIntervalMethod.assumptions],
    },
    manifests: {
      baseline: baseManifest,
      comparison: compManifest,
    },
    overall: summarizeFloorPairs(pairs),
    byCharacter,
    metrics: pairedMetrics(pairs),
    distribution: floorDistribution(pairs),
    rows: pairs.map((pair) => ({
      seed: pair.seed,
      character: pair.character,
      baseline: {
        floors: pair.baseline.floors,
        capped: isCapped(pair.baseline),
        outcome: pair.baseline.outcome,
      },
      comparison: {
        floors: pair.comparison.floors,
        capped: isCapped(pair.comparison),
        outcome: pair.comparison.outcome,
      },
      delta: cleanZero(pair.delta),
    })),
  };
}

export function pairedReportFilename(report) {
  const baseline = report.manifests.baseline;
  const comparison = report.manifests.comparison;
  const series = baseline?.series_id ? shortExperiment(baseline.series_id) : "series";
  if (report.panel === "final") return `final-eval-${series}.json`;
  const bRound = baseline?.round ?? "a";
  const cRound = comparison?.round ?? "b";
  return `paired-eval-${series}-r${bRound}-vs-r${cRound}.json`;
}

export function pairedReportJson(report) {
  return JSON.stringify(report, null, 2) + "\n";
}

function formatSigned(value, precision = 2) {
  if (value == null) return "—";
  const rounded = Number(value.toFixed(precision));
  if (rounded === 0) return (0).toFixed(precision);
  return `${rounded > 0 ? "+" : "-"}${Math.abs(rounded).toFixed(precision)}`;
}

function formatInterval(ci, precision = 2) {
  if (!ci?.available) return `Unavailable (${ci?.reason ?? "too few pairs"})`;
  return `[${formatSigned(ci.lower, precision)}, ${formatSigned(ci.upper, precision)}]`;
}

function formatNumber(value, precision = 2) {
  return value == null ? "—" : value.toFixed(precision);
}

export function pairedReportMarkdown(report) {
  const { manifests, overall, byCharacter, method, rows, panel, panelSettings, checkpoints, ancestry } = report;
  const isFinal = panel === "final";
  const bRound = manifests.baseline?.round ?? "?";
  const cRound = manifests.comparison?.round ?? "?";
  const headerLines = isFinal ? [
    "## Final Held-Out Evaluation · Frozen Baseline vs Candidate",
    "",
    "- Evaluation panel: Final (reserved held-out)",
    `- Series ID: \`${manifests.baseline?.series_id ?? "unavailable"}\``,
    `- Final panel settings: seeds ${panelSettings?.start_seed}–${panelSettings?.end_seed} (${panelSettings?.eval_runs} runs) · ${panelSettings?.simulations} sims · character ${panelSettings?.character} · Ascension ${panelSettings?.ascension} · ${panelSettings?.width}×${panelSettings?.layers}×${panelSettings?.heads}`,
    `- Baseline checkpoint: \`${checkpoints?.baseline?.model_revision ?? "unavailable"}\` (${checkpoints?.baseline?.label ?? "Baseline"})`,
    `- Candidate checkpoint: \`${checkpoints?.candidate?.model_revision ?? "unavailable"}\` (${checkpoints?.candidate?.label ?? "Candidate"})`,
    `- Baseline manifest: \`${manifests.baseline?.id ?? "unavailable"}\``,
    `- Candidate manifest: \`${manifests.comparison?.id ?? "unavailable"}\``,
    `- Ancestry coverage: ${ancestry?.status ?? "unknown"}${ancestry?.complete === false ? " (incomplete ancestry)" : ""}`,
  ] : [
    `## Paired Held-Out Evaluation · Round ${bRound} → Round ${cRound}`,
    "",
    "- Evaluation panel: Development",
    `- Series ID: \`${manifests.baseline?.series_id ?? "unavailable"}\``,
    `- Baseline manifest: \`${manifests.baseline?.id ?? "unavailable"}\` (Round ${bRound})`,
    `- Comparison manifest: \`${manifests.comparison?.id ?? "unavailable"}\` (Round ${cRound})`,
  ];
  const lines = [
    ...headerLines,
    `- Matched pairs: ${overall.pairs}`,
    `- Mean floors cleared: ${formatNumber(overall.baselineMeanFloors, 2)} → ${formatNumber(overall.comparisonMeanFloors, 2)}`,
    `- Mean paired difference (comparison − baseline): ${formatSigned(overall.meanDelta, 2)} floors`,
    `- 95% confidence interval: ${formatInterval(overall.confidenceInterval, 2)}`,
    `- Capped runs: Baseline ${overall.caps.baseline}/${overall.pairs} · Comparison ${overall.caps.comparison}/${overall.pairs} · Affected pairs ${overall.caps.either}/${overall.pairs}`,
    "",
    "### By character",
    "",
    "| Character | Pairs | Baseline mean | Comparison mean | Mean Δ floors | 95% CI | Baseline caps | Comparison caps |",
    "| --- | ---: | ---: | ---: | ---: | --- | ---: | ---: |",
    ...byCharacter.map((group) => {
      const label = characterBadges[group.character]?.name ?? group.character;
      return `| ${label} | ${group.pairs} | ${formatNumber(group.baselineMeanFloors, 2)} | ${formatNumber(group.comparisonMeanFloors, 2)} | ${formatSigned(group.meanDelta, 2)} | ${formatInterval(group.confidenceInterval, 2)} | ${group.caps.baseline} | ${group.caps.comparison} |`;
    }),
    "",
    "### Method & assumptions",
    "",
    `- Interval method: ${method.label} (\`${method.name}\`)`,
    `- Formula: ${method.formula}`,
    `- Cap handling: ${method.capHandling}`,
    ...method.assumptions.map((assumption) => `- Assumption: ${assumption}`),
    "",
    "### Matched seeds",
    "",
    "| Seed | Character | Baseline floors | Baseline capped | Comparison floors | Comparison capped | Δ floors |",
    "| ---: | --- | ---: | --- | ---: | --- | ---: |",
    ...rows.map((row) => {
      const label = characterBadges[row.character]?.name ?? row.character;
      return `| ${row.seed} | ${label} | ${row.baseline.floors} | ${row.baseline.capped ? "Yes" : "No"} | ${row.comparison.floors} | ${row.comparison.capped ? "Yes" : "No"} | ${formatSigned(row.delta, 0)} |`;
    }),
    "",
  ];
  return lines.join("\n");
}
