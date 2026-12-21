import assert from "node:assert/strict";
import { mkdtemp, readFile, rm } from "node:fs/promises";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { parseArgs } from "node:util";
import { attachRelay } from "../signaling/local.mjs";
import { pairedEvaluationReport, pairedReportFilename } from "../ui/src/evaluation_pairs.js";
import { waitFor, withChrome } from "./chrome.mjs";
import { loadSwarmAssets, serve } from "./hosting.mjs";
import { evalId, roundId, signAdmin, toHex, wireMessage } from "./protocol.mjs";

const { values: options } = parseArgs({
  options: {
    headless: { type: "boolean" },
    "skip-build": { type: "boolean" },
    chrome: { type: "string" },
  },
});
if (!options.headless) throw new Error("Run with --headless");

async function buildSignedFixture(room, engineVersion) {
  const keys = await crypto.subtle.generateKey("Ed25519", true, ["sign", "verify"]);
  const pin = toHex(await crypto.subtle.exportKey("raw", keys.publicKey));
  const seriesId = "paired-m5-fixture";
  const baseManifest = {
    series_id: seriesId,
    rounds: 5,
    workload: "campaign_self_play",
    character: "all",
    ascension: 0,
    simulations: 4,
    width: 16,
    heads: 2,
    layers: 1,
    learning_rate: 0.003,
    chunk_size: 1,
    eval_runs: 7,
    eval_start_seed: 1_000_000,
    strategic_replay_rounds: 1,
    tactical_replay_rounds: 3,
    engine_version: engineVersion,
  };

  const makeEval = async (round, floors, cappedIndices, modelRevision) => {
    const capped = new Set(cappedIndices);
    const manifest = await signAdmin("manifest", {
      ...baseManifest,
      id: evalId(seriesId, round),
      round,
      phase: "eval",
      start_seed: 1_000_000,
      chunk_count: floors.length,
      model_revision: modelRevision,
      created_at: 1_700_000_000_000 + round * 1000,
    }, room, keys.privateKey);
    const results = floors.map((total_floors, chunk_index) => {
      const isCapped = capped.has(chunk_index);
      return wireMessage("result", {
        manifest_id: manifest.id,
        chunk_index,
        peer_id: "fixture-peer",
        digest: `${round}${String(chunk_index).padStart(63, "0")}`,
        summary: {
          count: 1,
          wins: 0,
          losses: isCapped ? 0 : 1,
          truncated: isCapped ? 1 : 0,
          hp: isCapped ? 12 : 0,
          decisions: 40 + total_floors * 8,
          act_ii: Number(total_floors >= 8),
          act_iii: 0,
          total_floors,
          combats: total_floors,
          combat_wins: Math.max(0, total_floors - 1),
          combat_hp: total_floors * 8,
          combat_deck_size: total_floors * 11,
          card_claims: total_floors,
          card_skips: 1,
        },
      });
    });
    return { manifest, results };
  };

  // 7 mixed-character seeds (1000000..1000006):
  //   ironclad: seeds 1000000 (4 -> 8, baseline capped), 1000004 (5 -> 7)
  //   silent:   seeds 1000001 (6 -> 6), 1000005 (3 -> 7)
  //   defect:   seeds 1000002 (4 -> 3), 1000006 (5 -> 9)
  //   watcher:  seed  1000003 (7 -> 10)  [n = 1 small character group]
  const eval1 = await makeEval(1, [4, 6, 4, 7, 5, 3, 5], [0], "1".repeat(64));
  const eval2 = await makeEval(2, [8, 6, 3, 10, 7, 7, 9], [], "2".repeat(64));
  // Add a signed Round 5 training manifest + training report so Rounds 1 & 2 age out of the 3-round replay window.
  const train5 = await signAdmin("manifest", {
    ...baseManifest,
    id: roundId(seriesId, 5),
    round: 5,
    phase: "train",
    start_seed: 109,
    chunk_count: 2,
    model_revision: "4".repeat(64),
    created_at: 1_700_000_005_000,
  }, room, keys.privateKey);
  const training5 = await signAdmin("training", {
    manifest_id: train5.id,
    model_revision: "5".repeat(64),
    initial_loss: 1.5,
    epochs: [[1.2, 0.4], [1.1, 0.3], [1.0, 0.2]],
    examples: 100,
    optimizer_steps: 21,
    completed_at: 1_700_000_006_000,
    strategic_initial_loss: 0.5,
    strategic_epochs: [[0.4, 0.2], [0.3, 0.2], [0.2, 0.1]],
    strategic_examples: 20,
    strategic_optimizer_steps: 6,
    analytics_revision: "a".repeat(64),
  }, room, keys.privateKey);

  return {
    pin,
    eval1,
    eval2,
    messages: [eval1.manifest, ...eval1.results, eval2.manifest, ...eval2.results, train5, training5],
  };
}

async function verify(devtools, origin, engineVersion) {
  const fixtureRoom = "paired-m5-verify";
  const fixture = await buildSignedFixture(fixtureRoom, engineVersion);
  const expectedForward = pairedEvaluationReport(fixture.eval1, fixture.eval2);
  const expectedSwapped = pairedEvaluationReport(fixture.eval2, fixture.eval1);
  const downloadPath = await mkdtemp(join(tmpdir(), "spire-paired-export-"));
  const { browserContextId } = await devtools.call("Target.createBrowserContext");

  try {
    await devtools.call("Browser.setDownloadBehavior", {
      behavior: "allow", downloadPath, browserContextId,
    });
    const tab = await devtools.open(`${origin}/?room=${fixtureRoom}&admin=${fixture.pin}`, `(async () => {
      Object.defineProperty(navigator, "clipboard", {
        value: { writeText: async (text) => { window.copiedText = text; } },
      });
      const { LocalStore } = await import("/test-local-store.mjs");
      const store = new LocalStore(${JSON.stringify({ room: fixtureRoom, publicHex: fixture.pin, engineVersion })});
      // Persist only signed evaluation manifests & results; intentionally store zero replay blobs.
      await store.persist(${JSON.stringify(fixture.messages)});
    })()`, { browserContextId });

    const read = (expression) => devtools.evaluate(tab.sessionId, expression);

    await waitFor(() => read("swarmStatus().joined && swarmStatus().experiments.length === 3"),
      "control peer restores aged-out evaluation rounds without replay blobs");
    await read('document.querySelector("#show-experiments").click()');
    await waitFor(() => read('Boolean(document.querySelector("[data-compare-rounds]"))'),
      "Compare rounds entry point renders");
    await read('document.querySelector("[data-compare-rounds]").click()');
    await waitFor(() => read('Boolean(document.querySelector("#paired-evaluation[open]"))'),
      "Compare rounds dialog opens");

    // Verify replays are unavailable (outside replay window) while the paired report still renders.
    const availabilities = await read(`[...document.querySelectorAll("#paired-evaluation .availability")].map(el => el.textContent.trim())`);
    assert.equal(availabilities.length, 14);
    assert(availabilities.every((label) => label === "Outside replay window"));
    assert.equal(await read('document.querySelector(".patterns button.primary").disabled'), true);

    assert.equal(await read('Number(document.querySelector("[data-paired-count]").textContent)'), 7);
    const forwardDelta = await read('document.querySelector("[data-paired-delta]").textContent.trim()');
    const forwardCi = await read('document.querySelector("[data-paired-ci]").textContent.trim()');
    const forwardCaps = await read('document.querySelector("[data-paired-caps]").textContent.replace(/\\s+/g, " ").trim()');
    const fmt = (n) => `${n > 0 ? "+" : n < 0 ? "−" : ""}${Math.abs(n).toFixed(2)}`;
    assert.equal(forwardDelta, fmt(expectedForward.overall.meanDelta));
    assert.equal(forwardCi, `95% CI [${fmt(expectedForward.overall.confidenceInterval.lower)}, ${fmt(expectedForward.overall.confidenceInterval.upper)}]`);
    assert.equal(forwardCaps, "Capped runs: Baseline 1/7 · Comparison 0/7 · Affected pairs 1/7");

    // Verify by-character rows, including n=1 small group (Watcher) and one-sided cap (Ironclad).
    const charRows = await read(`[...document.querySelectorAll("[data-character-row]")].map((row) => ({
      character: row.dataset.characterRow,
      pairs: Number(row.querySelector("[data-character-pairs]").textContent),
      delta: row.querySelector("[data-character-delta]").textContent.trim(),
      ci: row.querySelector("[data-character-ci]").textContent.trim(),
      caps: row.querySelector("[data-character-caps]").textContent.trim(),
    }))`);
    assert.deepEqual(charRows.map(({ character }) => character), ["ironclad", "silent", "defect", "watcher"]);
    assert.equal(charRows[0].caps, "1 / 0");
    assert.equal(charRows[3].pairs, 1);
    assert.equal(charRows[3].ci, "Too few pairs (n < 2)");

    // Export JSON and verify exact match with shared calculation.
    await read('document.querySelector("#export-paired-report").click()');
    const forwardPath = join(downloadPath, pairedReportFilename(expectedForward));
    const exportedForward = await waitFor(async () => {
      try {
        return JSON.parse(await readFile(forwardPath, "utf8"));
      } catch (error) {
        if (error.code === "ENOENT") return false;
        throw error;
      }
    }, "browser downloads forward paired evaluation JSON");
    assert.deepEqual(exportedForward, expectedForward);

    // Copy Markdown and verify key content.
    await read('document.querySelector("#copy-paired-report").click()');
    const markdown = await waitFor(() => read("window.copiedText"), "Markdown report copied");
    assert.match(markdown, /Paired Held-Out Evaluation · Round 1 → Round 2/);
    assert.match(markdown, /Capped runs: Baseline 1\/7 · Comparison 0\/7 · Affected pairs 1\/7/);
    assert.match(markdown, /\| Watcher \| 1 \|/);
    assert.match(markdown, /Unavailable \(Requires at least 2 matched pairs\.\)/);

    // Swap rounds and verify reversal of difference, CI bounds, cap counts, and export.
    await read(`[...document.querySelectorAll("#paired-evaluation button")].find(b => b.textContent.trim() === "Swap rounds").click()`);
    await waitFor(() => read(`document.querySelector("[data-paired-delta]").textContent.trim() === ${JSON.stringify(fmt(expectedSwapped.overall.meanDelta))}`),
      "swapping rounds reverses the displayed floor difference");
    const swappedCi = await read('document.querySelector("[data-paired-ci]").textContent.trim()');
    const swappedCaps = await read('document.querySelector("[data-paired-caps]").textContent.replace(/\\s+/g, " ").trim()');
    assert.equal(swappedCi, `95% CI [${fmt(expectedSwapped.overall.confidenceInterval.lower)}, ${fmt(expectedSwapped.overall.confidenceInterval.upper)}]`);
    assert.equal(swappedCaps, "Capped runs: Baseline 0/7 · Comparison 1/7 · Affected pairs 1/7");

    await read('document.querySelector("#export-paired-report").click()');
    const swappedPath = join(downloadPath, pairedReportFilename(expectedSwapped));
    const exportedSwapped = await waitFor(async () => {
      try {
        return JSON.parse(await readFile(swappedPath, "utf8"));
      } catch (error) {
        if (error.code === "ENOENT") return false;
        throw error;
      }
    }, "browser downloads swapped paired evaluation JSON");
    assert.deepEqual(exportedSwapped, expectedSwapped);

    return {
      verified: true,
      replaysUnavailable: true,
      forwardDelta,
      forwardCi,
      swappedCi,
      exampleExport: exportedForward,
    };
  } finally {
    await devtools.call("Target.disposeBrowserContext", { browserContextId });
    await rm(downloadPath, { recursive: true, force: true });
  }
}

const assets = await loadSwarmAssets(options["skip-build"]);
assets.set("/test-local-store.mjs", {
  raw: await readFile(new URL("./local_store.mjs", import.meta.url)),
  type: "text/javascript",
});
const { engine_version: engineVersion } = JSON.parse(assets.get("/engine-version.json").raw.toString("utf8"));
const service = await serve(assets, { attach: attachRelay });
try {
  const result = await withChrome(options.chrome, (devtools) => verify(devtools, service.origin, engineVersion));
  console.log(JSON.stringify(result, null, 2));
} finally {
  for (const socket of service.relay.clients) socket.terminate();
  service.relay.close();
  service.server.closeAllConnections();
  service.server.close();
}
