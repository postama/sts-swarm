import assert from "node:assert/strict";
import test from "node:test";
import { comparisonJson, comparisonMarkdown, experimentExport, experimentMarkdown } from "./experiment_export.js";

const run = {
  manifest: {
    id: "round-2", workload: "campaign_self_play", start_seed: 101,
    chunk_count: 2, chunk_size: 2, model_revision: "model",
  },
  lifecycle: { status: "active", revision: 0 },
  results: [0, 1].map((chunk_index) => ({
    chunk_index, peer_id: "worker",
    summary: {
      count: 2, wins: 1, losses: 1, truncated: 0, hp: 8, decisions: 250,
      act_ii: 2 - chunk_index, act_iii: chunk_index, total_floors: 30 + 2 * chunk_index,
      combats: 10, combat_wins: 8, combat_hp: 75, combat_deck_size: 150, card_claims: 6, card_skips: 2,
    },
  })),
  parity: { matchedChunks: null, mismatches: 0 },
  training: { strategic_epochs: [[1.2], [0.825]], epochs: [[0.5], [-0.125]] },
  elapsedSeconds: 2.5,
};

test("Full-Run Self-Play exports campaign metrics and timed throughput after the live rate decays", () => {
  const data = experimentExport(run, [], 0);
  assert.equal(data.status, "Complete");
  assert.equal(data.aggregate.simsPerSec, 1.6);
  assert.equal(data.aggregate.elapsedSeconds, 2.5);
  assert.equal(data.aggregate.combatWinPercent, 80);
  assert.equal(data.aggregate.strategicLoss, 0.825);
  assert.equal(data.aggregate.tacticalLoss, -0.125);
  const lines = experimentMarkdown(data).split("\n");
  for (const line of [
    "- Mean Floors: 15.5", "- Act II %: 75.0%", "- Act III %: 25.0%",
    "- Combat Win %: 80.0%", "- Mean Combat HP: 7.5", "- Mean Deck Size: 15.0",
    "- Strategic loss: 0.8250", "- Tactical loss: -0.1250",
    "- Elapsed seconds: 2.5", "- Elapsed sims/s: 1.60",
  ]) assert.ok(lines.includes(line), line);
  assert.match(experimentMarkdown(experimentExport({ ...run, elapsedSeconds: 100 }, [], 0)),
    /^- Elapsed sims\/s: 0\.0400$/m);
});

test("Full-Run Self-Play uses empty values when observations are unavailable", () => {
  const data = experimentExport({ ...run, results: [], training: undefined, elapsedSeconds: null }, [], 120);
  for (const key of [
    "meanFloors", "actIIPercent", "actIIIPercent", "combatWinPercent", "meanCombatHp", "meanDeckSize",
    "strategicLoss", "tacticalLoss", "elapsedSeconds", "simsPerSec",
  ]) assert.equal(data.aggregate[key], null, key);
  assert.match(experimentMarkdown(data), /^- Elapsed sims\/s: —$/m);
});

test("comparison exports preserve workload, Ascension, and every row, escaping Markdown labels", () => {
  const row = {
    seriesId: "series-one", label: "A | B <C> *test*",
    config: { width: 24, layers: 2, heads: 4, learningRate: 0.003, simulations: 6, evalRuns: 8, evalStartSeed: 1_000_000 },
    roundsCompleted: 1, roundsTotal: 2, runsCompleted: 10, runsTotal: 20, elapsedSeconds: 90,
    evalRound: 1, evalMetrics: { meanFloors: 10.125, actIIPercent: 75, actIIIPercent: 25, winPercent: 12.5 },
    losses: [["Strategic loss", -0.125], ["Tactical loss", 0.5]], status: "Active",
  };
  const data = {
    workload: "campaign_self_play", ascension: 6,
    rows: [row, { ...row, seriesId: "series-two", label: "Pending", evalMetrics: null, losses: [], status: "Eval queued" }],
  };
  assert.deepEqual(JSON.parse(comparisonJson(data)), data);
  const markdown = comparisonMarkdown(data);
  assert.equal(markdown.split("\n").filter((line) => line.startsWith("|")).length, 4);
  for (const text of [
    "Full-Run Self-Play · Ascension 6", "A \\| B &lt;C&gt; \\*test\\*<br>series-one",
    "24×2×4<br>lr 0.003 · 6 sims<br>Eval seeds 1000000–1000007", "1/2 rounds<br>10/20 runs",
    "1.5 min", "Mean Floors 10.1<br>Act II 75.0% · Act III 25.0%<br>Win 12.5%",
    "Strategic loss -0.1250<br>Tactical loss 0.5000", "Pending<br>series-two", "| — | — | Eval queued |",
  ]) assert.ok(markdown.includes(text), text);
});
