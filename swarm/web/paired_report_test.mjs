import assert from "node:assert/strict";
import { mkdtemp, readFile, rm } from "node:fs/promises";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { parseArgs } from "node:util";
import { attachRelay } from "../signaling/local.mjs";
import { pairedEvaluationReport, pairedReportFilename } from "../ui/src/evaluation_pairs.js";
import { waitFor, withChrome } from "./chrome.mjs";
import { loadSwarmAssets, serve } from "./hosting.mjs";
import { buildSignedFixture } from "./signed_fixture.mjs";

const { values: options } = parseArgs({
  options: {
    headless: { type: "boolean" },
    "skip-build": { type: "boolean" },
    chrome: { type: "string" },
  },
});
if (!options.headless) throw new Error("Run with --headless");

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
