import { otpControlVm, otpEvalId, otpRoundId } from "./otp_bridge.mjs";
import assert from "node:assert/strict";
import { createHash } from "node:crypto";
import { mkdir, mkdtemp, readFile, rm, writeFile } from "node:fs/promises";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { parseArgs } from "node:util";
import { attachRelay } from "../signaling/local.mjs";
import { pairedEvaluationReport } from "../ui/src/evaluation_pairs.js";
import { pinAuthority, signAdmin, toHex } from "./protocol.mjs";
import { verifyAdminMessage } from "./test/admin.mjs";
import { inspectorPlayback, mobileInspectorLayout, reports, selectExperiment, waitFor, withChrome } from "./chrome.mjs";
import { loadSwarmAssets, serve } from "./hosting.mjs";

const { values: options } = parseArgs({ options: {
  headless: { type: "boolean" }, "skip-build": { type: "boolean" }, chrome: { type: "string" },
} });
if (!options.headless) throw new Error("Run with --headless");

const room = "campaign-learn";
const runs = 2;

function splitPhases({ experiments, ...status }) {
  return {
    ...status,
    experiments: experiments.filter(({ manifest }) => manifest.phase === "train"),
    evaluations: experiments.filter(({ manifest }) => manifest.phase === "eval"),
  };
}

function assertCloseOrNull(actual, expected, tolerance, label) {
  if (expected === null) {
    assert.equal(actual, null, `${label} should be null`);
    return;
  }
  assert.equal(typeof actual, "number", `${label} should be a number`);
  assert.ok(
    Math.abs(actual - expected) <= tolerance,
    `${label}: expected ${actual} to be within ${tolerance} of ${expected}`,
  );
}

function assertSummaryClose(actual, expected, tolerance, label) {
  for (const key of ["character", "pairs", "degreesOfFreedom", "improved", "unchanged", "regressed"]) {
    assert.equal(actual[key], expected[key], `${label}.${key}`);
  }
  assert.deepEqual(actual.caps, expected.caps, `${label}.caps`);
  for (const key of ["level", "available", "reason"]) {
    assert.equal(actual.confidenceInterval[key], expected.confidenceInterval[key], `${label}.confidenceInterval.${key}`);
  }
  for (const key of ["baselineMeanFloors", "comparisonMeanFloors", "meanDelta", "sampleSd", "standardError", "criticalValue", "marginOfError"]) {
    assertCloseOrNull(actual[key], expected[key], tolerance, `${label}.${key}`);
  }
  assertCloseOrNull(actual.confidenceInterval.lower, expected.confidenceInterval.lower, tolerance, `${label}.confidenceInterval.lower`);
  assertCloseOrNull(actual.confidenceInterval.upper, expected.confidenceInterval.upper, tolerance, `${label}.confidenceInterval.upper`);
}

function assertPairedReportClose(actual, expected, tolerance = 1e-12) {
  assert.equal(actual.version, expected.version);
  assert.deepEqual(actual.method, expected.method);
  assert.deepEqual(actual.manifests, expected.manifests);
  assert.deepEqual(actual.metrics, expected.metrics);
  assert.deepEqual(actual.distribution, expected.distribution);
  assert.deepEqual(actual.rows, expected.rows);
  assertSummaryClose(actual.overall, expected.overall, tolerance, "overall");
  assert.equal(actual.byCharacter.length, expected.byCharacter.length);
  for (let i = 0; i < expected.byCharacter.length; i++) {
    assertSummaryClose(actual.byCharacter[i], expected.byCharacter[i], tolerance, `byCharacter[${i}]`);
  }
}

async function checkPairedEvaluation(devtools, tab, evaluations) {
  const read = (expression) => devtools.evaluate(tab.sessionId, expression);
  const click = (selector) => read(`document.querySelector(${JSON.stringify(selector)}).click()`);
  const change = (selector, value) => read(`(() => {
    const input = document.querySelector(${JSON.stringify(selector)});
    input.value = ${JSON.stringify(value)};
    input.dispatchEvent(new Event("change", { bubbles: true }));
  })()`);
  const clickText = (selector, text) => read(
    `[...document.querySelectorAll(${JSON.stringify(selector)})].find(button => button.textContent.trim() === ${JSON.stringify(text)}).click()`,
  );
  const captureDir = process.env.SWARM_COMPARISON_ARTIFACTS;
  async function screenshot(name) {
    if (!captureDir) return;
    await mkdir(captureDir, { recursive: true });
    const { data } = await devtools.call("Page.captureScreenshot", {}, tab.sessionId);
    await writeFile(join(captureDir, `${name}.png`), Buffer.from(data, "base64"));
  }

  async function themeForScreenshot(theme) {
    await devtools.call("Emulation.setEmulatedMedia", { features: [{ name: "prefers-color-scheme", value: theme }] }, tab.sessionId);
    await waitFor(() => read(`document.documentElement.dataset.theme === "${theme}"`), `${theme} theme`);
    if (captureDir) await new Promise((resolve) => setTimeout(resolve, 180));
  }

  await devtools.call("Target.activateTarget", { targetId: tab.targetId });
  await read(`document.querySelector('[aria-label="Dismiss invite notice"]')?.click()`);
  await click("#show-insights");
  await waitFor(() => read('document.querySelector("#trends-status")?.textContent.includes("3/3 rounds loaded")'), "training insights use three genuine rounds");
  const thirdTrainingRound = await read('document.querySelector("#training-range-start option:last-child").value');
  await change("#training-range-start", thirdTrainingRound);
  assert.match(await read('document.querySelector(".research-lead .reading").innerText'), /^R3/);
  assert.equal(await read('!!document.querySelector(".research-lead canvas")'), false);
  await read(`(() => {
    const range = document.querySelector("#training-range-start");
    range.selectedIndex = 0;
    range.dispatchEvent(new Event("change", { bubbles: true }));
  })()`);
  await waitFor(() => read('!!document.querySelector(".research-lead canvas")'), "training timeline restored");
  for (const [width, height] of [[1440, 960], [768, 900], [390, 844], [390, 620]]) {
    await devtools.call("Emulation.setDeviceMetricsOverride", { width, height, deviceScaleFactor: 1, mobile: width === 390 }, tab.sessionId);
    for (const theme of ["light", "dark"]) {
      await themeForScreenshot(theme);
      await read("window.scrollTo(0, 0)");
      assert(await read("document.documentElement.scrollWidth === innerWidth"));
      await screenshot(`training-insights-${width}x${height}-${theme}`);
    }
  }
  await click('table[aria-label="Cards"] tbody th button');
  assert.match(await read('document.querySelector("#card-study").textContent'), /Selected in \d+ of \d+ offers/);
  await screenshot("training-card-mobile");
  await clickText(".insights-nav button", "Paired evaluation");
  await clickText(".evaluation-entry button", "Compare rounds →");
  await waitFor(() => read('!!document.querySelector("#paired-evaluation[open]")'), "Insights opens the matching pair");
  assert.equal(await read('!!document.querySelector(".coverage")'), false);
  await clickText("#paired-evaluation .masthead button", "← Back");
  await click("#show-experiments");
  await devtools.call("Emulation.clearDeviceMetricsOverride", {}, tab.sessionId);
  await themeForScreenshot("light");
  await click("[data-compare-rounds]");
  await waitFor(() => read('!!document.querySelector("#paired-evaluation[open]")'), "paired evaluation opens");
  const selectors = ['[aria-label="Baseline round"]', '[aria-label="Comparison round"]'];
  const rounds = () => read(`[${selectors.map((selector) => `document.querySelector(${JSON.stringify(selector)}).value`).join(",")}]`);
  const [first, second, third] = evaluations;
  assert.deepEqual(await rounds(), [second.manifest.id, third.manifest.id]);
  assert.equal(await read('Number(document.querySelector("[data-paired-count]").textContent)'), third.results.length);
  await clickText("#paired-evaluation button", "Swap rounds");
  assert.deepEqual(await rounds(), [third.manifest.id, second.manifest.id]);
  await change(selectors[0], first.manifest.id);
  assert.deepEqual(await rounds(), [first.manifest.id, second.manifest.id]);
  const right = new Map(second.results.map((entry) => [entry.chunk_index, entry.summary.total_floors]));
  const expected = first.results.map(({ chunk_index, summary }) => [
    first.manifest.start_seed + chunk_index, summary.total_floors, right.get(chunk_index),
  ]).sort(([a], [b]) => a - b);
  const displayed = await read(`[...document.querySelectorAll("[data-pair-seed]")].map(row =>
    [...row.querySelectorAll("span > strong")].map(cell => Number(cell.textContent)))`);
  assert.deepEqual(displayed.sort(([a], [b]) => a - b), expected);
  assert.deepEqual(
    await read('[...document.querySelectorAll("[data-character-row]")].map((row) => row.dataset.characterRow)'),
    ["ironclad", "silent", "defect", "watcher"],
  );
  const exportedReport = JSON.parse(await read(`(async () => {
    const original = URL.createObjectURL;
    const click = HTMLAnchorElement.prototype.click;
    try {
      HTMLAnchorElement.prototype.click = () => {};
      const captured = new Promise((resolve) => {
        URL.createObjectURL = (blob) => { resolve(blob.text()); return original(blob); };
      });
      document.querySelector("#export-paired-report").click();
      return await captured;
    } finally {
      URL.createObjectURL = original;
      HTMLAnchorElement.prototype.click = click;
    }
  })()`));
  const expectedReport = pairedEvaluationReport(first, second);
  const fmtSigned = (value) => {
    const number = Number(value.toFixed(2));
    return `${number > 0 ? "+" : number < 0 ? "−" : ""}${Math.abs(number).toFixed(2)}`;
  };
  assert.equal(await read('document.querySelector("[data-paired-delta]").textContent.trim()'),
    fmtSigned(expectedReport.overall.meanDelta));
  assert.equal(await read('document.querySelector("[data-paired-ci]").textContent.trim()'),
    `95% CI [${fmtSigned(expectedReport.overall.confidenceInterval.lower)}, ${fmtSigned(expectedReport.overall.confidenceInterval.upper)}]`);
  assertPairedReportClose(exportedReport, expectedReport, 1e-12);
  await devtools.call("Emulation.setDeviceMetricsOverride", { width: 1440, height: 960, deviceScaleFactor: 1, mobile: false }, tab.sessionId);
  await screenshot("paired-evaluation-desktop");

  const replay = "#paired-inspector";
  const slider = () => read(`document.querySelector('${replay} input[type=range]').valueAsNumber`);
  const ready = () => read(`document.querySelectorAll('${replay} .single-link').length === 2 &&
    !!document.querySelector('${replay} .route button')`);
  assert.equal(await read('!!document.querySelector("#paired-evaluation progress")'), false);
  await read(`(() => {
    const post = Worker.prototype.postMessage;
    window.restoreAnalysisWorker = () => { Worker.prototype.postMessage = post; };
    Worker.prototype.postMessage = function(message, ...args) {
      if (message?.mode === "playback") return;
      return post.call(this, message, ...args);
    };
  })()`);
  await clickText(".patterns button", "Analyze replay differences");
  await waitFor(() => read('!!document.querySelector(".patterns progress")'), "analysis progress is visible");
  await clickText(".patterns button", "Cancel analysis");
  assert.match(await read('document.querySelector(".coverage").textContent'), /Analysis canceled/);
  await read("window.restoreAnalysisWorker()");
  const blockedSeed = expected.at(-1)[0];
  await read(`(async () => {
    const { ReplayWorker } = await import("/replay.mjs");
    const inspect = ReplayWorker.prototype.inspect;
    window.restoreAnalysisWorker = () => { ReplayWorker.prototype.inspect = inspect; };
    ReplayWorker.prototype.inspect = function(manifest, result, seed, readBlob, options) {
      const read = seed === ${blockedSeed}
        ? () => Promise.reject(new Error("No peer started the recording transfer."))
        : readBlob;
      return inspect.call(this, manifest, result, seed, read, options);
    };
  })()`);
  await clickText(".patterns button", "Analyze remaining pairs");
  await waitFor(() => read(`document.querySelector(".coverage").textContent.includes("${expected.length - 1} analyzed") &&
    document.querySelector(".coverage").textContent.includes("1 could not be retrieved") &&
    document.querySelector(".coverage").textContent.includes("Last pass")`), "partial results include the missing replay");
  await read("window.restoreAnalysisWorker()");
  const sampleMemory = async () => {
    await devtools.call("HeapProfiler.collectGarbage", {}, tab.sessionId);
    const { usedSize } = await devtools.call("Runtime.getHeapUsage", {}, tab.sessionId);
    return Math.round(usedSize / 1024);
  };
  const partialHeapKiB = await sampleMemory();
  await clickText(".patterns button", "Analyze remaining pairs");
  await waitFor(() => read(`document.querySelector(".coverage").textContent.includes("${expected.length} analyzed") &&
    document.querySelector(".coverage").textContent.includes("0 could not be retrieved")`), "genuine pair retry completes");
  const fullHeapKiB = await sampleMemory();
  await waitFor(() => read('!!document.querySelector(".finding-row")'), "recurring findings");
  const findings = await read('[...document.querySelectorAll(".finding-row")].slice(0, 10).map(row => row.innerText)');
  await click(".finding-row");
  const occurrence = await read(`(() => {
    const example = document.querySelector("[data-evidence-position]");
    return { position: Number(example.dataset.evidencePosition), label: example.innerText };
  })()`);
  const coverage = await read('document.querySelector(".coverage").innerText');
  const evidenceScroll = await read(`(() => {
    document.querySelector("[data-evidence-position]").scrollIntoView({ block: "center" });
    return document.querySelector("#paired-evaluation").scrollTop;
  })()`);
  await click("[data-evidence-position]");
  await waitFor(ready, "evidence replays opened");
  assert.equal(await slider(), occurrence.position);
  await screenshot("behavior-evidence-gameplay");
  const nextPosition = await read('Number(document.querySelectorAll("[data-evidence-position]")[1].dataset.evidencePosition)');
  await click('[aria-label="Next example"]');
  await waitFor(async () => await ready() && await slider() === nextPosition, "next occurrence opens at its recorded moment");
  await click(`${replay} .back`);
  assert(await read('!!document.querySelector(".finding-row[aria-expanded=true]")'));
  assert.equal(await read('document.querySelector("#paired-evaluation").scrollTop'), evidenceScroll);
  for (const [width, height] of [[1440, 960], [768, 900], [390, 844], [390, 620]]) {
    await devtools.call("Emulation.setDeviceMetricsOverride", { width, height, deviceScaleFactor: 1, mobile: width === 390 }, tab.sessionId);
    for (const theme of ["light", "dark"]) {
      await themeForScreenshot(theme);
      await read('document.querySelector(".patterns").scrollIntoView()');
      assert(await read('document.querySelector("#paired-evaluation").scrollWidth <= innerWidth'));
      await screenshot(`behavior-findings-${width}x${height}-${theme}`);
    }
  }
  await devtools.call("Emulation.setDeviceMetricsOverride", { width: 1440, height: 960, deviceScaleFactor: 1, mobile: false }, tab.sessionId);
  await themeForScreenshot("light");
  await clickText("#paired-evaluation button", "Swap rounds");
  assert.equal(await read('!!document.querySelector(".coverage")'), false);
  const startAnalysis = performance.now();
  await clickText(".patterns button", "Analyze replay differences");
  await waitFor(() => read(`document.querySelector(".coverage").textContent.includes("${expected.length} analyzed") &&
    document.querySelector(".coverage").textContent.includes("Last pass")`), "swapped rounds reanalyzed");
  const analysisMs = Math.round(performance.now() - startAnalysis);
  const reversal = new Map([
    ["More recorded turns", "Fewer recorded turns"], ["Fewer recorded turns", "More recorded turns"],
    ["Lower exit HP", "Higher exit HP"], ["Higher exit HP", "Lower exit HP"],
    ["Less HP retained in enemy phase", "More HP retained in enemy phase"],
    ["More HP retained in enemy phase", "Less HP retained in enemy phase"],
  ]);
  const directional = findings.map((row) => row.split("\n")).find(([pattern]) => reversal.has(pattern));
  assert(directional, "the fixture has a recurring directional finding");
  const swapped = await read('[...document.querySelectorAll(".finding-row")].map(row => row.innerText)');
  assert(swapped.some((row) => {
    const [pattern, context, opportunities, affected] = row.split("\n");
    return pattern === reversal.get(directional[0]) && context === directional[1] &&
      opportunities === directional[2] && affected === directional[3];
  }), "swapping rounds reverses the pattern and preserves coverage");
  await clickText("#paired-evaluation button", "Swap rounds");

  const interesting = expected.toSorted((a, b) => Math.abs(b[2] - b[1]) - Math.abs(a[2] - a[1]))[0];
  // Exercise the UI's one-sided availability path without pruning genuine data.
  await read(`(() => {
    const post = Worker.prototype.postMessage;
    window.restoreComparisonWorker = () => { Worker.prototype.postMessage = post; };
    Worker.prototype.postMessage = function(message, ...args) {
      if (message?.mode === "playback") return;
      return post.call(this, message, ...args);
    };
  })()`);
  await click(`[data-pair-seed="${interesting[0]}"]`);
  await waitFor(() => read(`!!document.querySelector('${replay} [data-retrieval-stage="queued"]')`),
    "one paired replay reports waiting for the busy replay worker");
  await click(`${replay} .back`);
  await read("window.restoreComparisonWorker()");
  await waitFor(() => read(`!document.querySelector('${replay}')`), "closing the comparison cancels both replays");

  await read(`(async () => {
    const { ReplayWorker } = await import("/replay.mjs");
    const inspect = ReplayWorker.prototype.inspect;
    window.restoreComparisonWorker = () => { ReplayWorker.prototype.inspect = inspect; };
    ReplayWorker.prototype.inspect = function(manifest, result, seed, readBlob, options) {
      const read = manifest.id === ${JSON.stringify(second.manifest.id)}
        ? () => Promise.reject(new Error("This experience is outside the retained replay window."))
        : readBlob;
      return inspect.call(this, manifest, result, seed, read, options);
    };
  })()`);
  await click(`[data-pair-seed="${interesting[0]}"]`);
  await waitFor(() => read(`!!document.querySelector('[aria-label="Replay seed"]')`), "paired workspace opens");
  await waitFor(() => read(`document.querySelector('${replay} [role=alert]')?.textContent.includes("Replay record unavailable") &&
    document.querySelectorAll('${replay} .single-link').length === 1 && !!document.querySelector('${replay} .route button')`),
    "an unavailable comparison retains the baseline route");
  await read("window.restoreComparisonWorker()");
  // Rapid changes cancel obsolete work and restart with genuine replays.
  await clickText(`${replay} button`, "Retry replays");
  await change('[aria-label="Replay seed"]', expected.at(-1)[0]);
  await change('[aria-label="Replay seed"]', interesting[0]);
  await waitFor(ready, "both genuine evaluation traces reconstructed", 60_000);
  assert.equal(await read(`Number(document.querySelector('[aria-label="Replay seed"]').value)`), interesting[0]);
  assert.deepEqual(await read(`[...document.querySelectorAll('${replay} .outcome .kicker')].map(node => node.textContent.trim())`),
    ["Baseline · Round 1", "Comparison · Round 2"]);
  await click('[aria-label="Play comparison"]');
  await waitFor(async () => await slider() > 0, "coordinated playback moves");
  await click('[aria-label="Pause comparison"]');
  const paused = await slider();
  await new Promise((resolve) => setTimeout(resolve, 1400));
  assert.equal(await slider(), paused);
  await click('[aria-label="Next action"]');
  assert.equal(await slider(), paused + 1);
  await click('[aria-label="Previous action"]');
  assert.equal(await slider(), paused);
  if (await read(`[...document.querySelectorAll('${replay} footer button')].some(button =>
    button.textContent.trim() === "First difference" && !button.disabled)`)) {
    await clickText(`${replay} footer button`, "First difference");
    assert(await read(`!!document.querySelector('${replay} .difference')`));
  }
  const difference = await read(`document.querySelector('${replay} .difference')?.textContent.trim()`);
  await click('[aria-label="Restart comparison"]');
  await click('[aria-label="Next floor"]');
  assert.equal(await read(`!!document.querySelector('${replay} .route button[aria-current]')`), true);
  await click('[aria-label="Previous floor"]');
  assert.equal(await slider(), 0);
  const route = await read(`(async () => {
    const buttons = () => document.querySelectorAll('${replay} .route button');
    const route = [];
    for (let index = 0; index < buttons().length; index++) {
      buttons()[index].click();
      await Promise.resolve();
      const outcomes = [...document.querySelectorAll('${replay} .outcome')].map(node => ({
        room: node.querySelector("h4").textContent, result: node.querySelector(".floor-result").textContent.trim(),
        hp: node.querySelector(".hp-label")?.textContent.trim(),
      }));
      route.push({ index, outcomes });
    }
    return route;
  })()`);
  if (interesting[1] !== interesting[2]) {
    assert(route.some(({ outcomes }) => outcomes.some(({ result }) => result === "Not reached")));
  }
  const divergence = route.find(({ outcomes: [a, b] }) => a.room !== b.room &&
    ![a.result, b.result].some(result => result === "Not reached" || result === "No room at this position"));
  if (divergence) {
    await read(`document.querySelectorAll('${replay} .route button')[${divergence.index}].click()`);
    const button = await read(`[...document.querySelectorAll('${replay} .independent button')].find(button =>
      !button.disabled)?.getAttribute("aria-label")`);
    if (button) {
      const before = await slider();
      await click(`[aria-label="${button}"]`);
      assert.equal(await slider(), before, "one side can move through a divergent room independently");
    }
  }
  const matchesCombat = ({ outcomes: [a, b] }) => a.room === b.room && /turn/.test(a.result) && /turn/.test(b.result);
  const selected = route.find((row) => matchesCombat(row) && row.outcomes[0].result.split(" · ")[0] !== row.outcomes[1].result.split(" · ")[0]) ??
    route.find((row) => matchesCombat(row) && row.outcomes[0].hp !== row.outcomes[1].hp) ?? route.find(matchesCombat);
  if (selected) {
    await read(`document.querySelectorAll('${replay} .route button')[${selected.index}].click()`);
    for (let i = 0; i < 15 && await read(`document.querySelectorAll('${replay} .combat-content').length < 2`); i++) {
      await click('[aria-label="Next action"]');
    }
  }
  const outcomes = await read(`[...document.querySelectorAll('${replay} .outcome')].map(node => node.innerText)`);
  for (const [width, height] of [[1440, 960], [768, 900], [390, 844], [390, 620]]) {
    await devtools.call("Emulation.setDeviceMetricsOverride", { width, height, deviceScaleFactor: 1, mobile: width === 390 }, tab.sessionId);
    for (const theme of ["light", "dark"]) {
      await themeForScreenshot(theme);
      const layout = await read(`(() => {
        const dialog = document.querySelector('${replay}');
        const active = [...dialog.querySelectorAll(".scene")].filter(node => getComputedStyle(node).display !== "none");
        return { overflow: dialog.scrollWidth > innerWidth ||
          dialog.querySelector("main").scrollWidth > innerWidth,
          scenes: active.length, controls: dialog.querySelector("footer").getBoundingClientRect().bottom <= innerHeight };
      })()`);
      assert.deepEqual(layout, { overflow: false, scenes: width > 900 ? 2 : 1, controls: true });
      if (width <= 900) {
        await clickText(`${replay} .scene-switch button`, "Round 2");
        assert(await read(`!!document.querySelector('${replay} .scene.active[aria-label="Round 2 scene"]')`));
      }
      await screenshot(`paired-replay-${width}x${height}-${theme}`);
    }
  }
  const step = await slider();
  await click(`${replay} .single-link`);
  await waitFor(() => read('document.querySelector("#run-inspector #inspector-scrubber") !== null'), "individual run opens from paired playback");
  assert.match(await read('document.querySelector("#run-inspector .run-id").textContent'), new RegExp(String(interesting[0])));
  await click('#run-inspector .back');
  assert.equal(await slider(), step);
  await click(`${replay} .back`);
  await clickText("#paired-evaluation .masthead button", "← Back");
  await devtools.call("Emulation.clearDeviceMetricsOverride", {}, tab.sessionId);

  assert(await read(selectExperiment(second.manifest.id)), "completed evaluation round opens");
  await waitFor(() => read(`!!document.querySelector('[aria-label="Replay seed ${interesting[0]}"]')`), "evaluation run list");
  await click(`[aria-label="Replay seed ${interesting[0]}"]`);
  await waitFor(() => read('!!document.querySelector("#run-inspector #inspector-floor-title")'), "evaluation replay loaded");
  await click("#run-inspector #inspector-step-forward");
  const originStep = await read('document.querySelector("#inspector-scrubber").valueAsNumber');
  await clickText("#run-inspector .masthead button", "Compare seed");
  await waitFor(ready, "comparison opens on the originating evaluation seed");
  assert.equal(await read('Number(document.querySelector("#paired-inspector select").value)'), interesting[0]);
  await click(`${replay} .back`);
  await clickText("#paired-evaluation .masthead button", "← Back");
  await waitFor(() => read('!!document.querySelector("#run-inspector #inspector-floor-title")'), "original evaluation run restored");
  assert.equal(await read('document.querySelector("#inspector-scrubber").valueAsNumber'), originStep);
  await click("#run-inspector .back");
  await clickText("button", "← All experiments");
  return { seed: interesting[0], floors: interesting.slice(1), difference, outcomes,
    behavior: { analysisMs, partialHeapKiB, fullHeapKiB, coverage, findings, occurrence } };
}

function instrument(control = false) {
  window.campaignEvidence = { sent: {}, requested: {}, workerBoots: 0, workers: 0, epochs: [], chartText: [] };
  const evidence = window.campaignEvidence;
  window.Worker = class extends Worker {
    constructor(url, options) {
      const target = String(url);
      if (!target.endsWith("/out/worker.mjs")) {
        evidence.workerBoots++;
        if (control) throw new Error("The Insights control peer attempted to start a compute worker");
      }
      super(url, options);
      if (target.endsWith("/train_worker.mjs")) {
        evidence.workers++;
        this.addEventListener("message", ({ data }) => {
          if (data.epoch) evidence.epochs.push([data.brain, data.epoch]);
        });
      }
    }
  };
  const channels = new Set();
  const send = RTCDataChannel.prototype.send;
  evidence.fetchAnalytics = async (digest) => {
    const { protocolVersion } = await import("/protocol.mjs");
    const { sha256 } = await import("/blobs.mjs");
    const channel = [...channels].find((channel) => channel.readyState === "open");
    const parts = [];
    const { promise, resolve } = Promise.withResolvers();
    const received = ({ data }) => {
      const message = JSON.parse(data);
      if (message.type !== "blob_part" || message.digest !== digest) return;
      parts.push(Uint8Array.fromBase64(message.data));
      if (parts.length === message.parts) resolve();
    };
    channel.addEventListener("message", received);
    try {
      channel.send(JSON.stringify({ type: "blob_request", protocol_version: protocolVersion, digest }));
      await Promise.race([promise, new Promise((_, reject) => {
        setTimeout(() => reject(new Error("Timed out fetching campaign analytics over WebRTC")), 10_000);
      })]);
      const bytes = await new Blob(parts).arrayBuffer();
      return { hash: await sha256(bytes), rollup: JSON.parse(new TextDecoder().decode(bytes)) };
    } finally {
      channel.removeEventListener("message", received);
    }
  };
  RTCDataChannel.prototype.send = function (text) {
    channels.add(this);
    const message = JSON.parse(text);
    if (message.type === "blob_request") {
      evidence.requested[message.digest] = (evidence.requested[message.digest] ?? 0) + 1;
    }
    const key = message.type === "blob_part" ? message.digest : message.type === "manifest" ? message.id : null;
    if (key) evidence.sent[key] = (evidence.sent[key] ?? 0) + 1;
    return send.call(this, text);
  };
  const fill = CanvasRenderingContext2D.prototype.fillText;
  CanvasRenderingContext2D.prototype.fillText = function (text, ...args) {
    const label = String(text);
    if (this.canvas.getAttribute("aria-label") === "Progress Across Runs" && !evidence.chartText.includes(label)) {
      evidence.chartText.push(label);
    }
    return fill.call(this, text, ...args);
  };
  const clear = CanvasRenderingContext2D.prototype.clearRect;
  CanvasRenderingContext2D.prototype.clearRect = function (...args) {
    if (this.canvas.getAttribute("aria-label") === "Progress Across Runs") evidence.chartPoints = new Set();
    return clear.apply(this, args);
  };
  const arc = CanvasRenderingContext2D.prototype.arc;
  CanvasRenderingContext2D.prototype.arc = function (x, ...args) {
    if (this.canvas.getAttribute("aria-label") === "Progress Across Runs") evidence.chartPoints?.add(x);
    return arc.call(this, x, ...args);
  };
}

async function inspectCache(evaluate, tab, pin, run, digest, examples) {
  return evaluate(tab, `(async () => {
    const { sha256 } = await import("/blobs.mjs");
    const { decodeCampaignModel } = await import("/campaign_model.mjs");
    const { readCampaignExperience } = await import("/campaign_experience.mjs");
    const request = indexedDB.open("spire-swarm");
    const db = await new Promise((resolve, reject) => {
      request.onsuccess = () => resolve(request.result);
      request.onerror = () => reject(request.error);
    });
    try {
      const read = (hash) => new Promise((resolve, reject) => {
        const request = db.transaction("experience").objectStore("experience")
          .get(${JSON.stringify([room, pin, run.manifest.engine_version])}.concat(hash));
        request.onsuccess = () => resolve(request.result?.bytes);
        request.onerror = () => reject(request.error);
      });
      const bytes = await read(${JSON.stringify(digest)});
      if (!bytes) return null;
      const model = decodeCampaignModel(bytes);
      const details = {};
      for (const [brain, { weights, optimizer }] of Object.entries(model)) {
        details[brain] = {
          weights: await sha256(weights), first: await sha256(optimizer.first), second: await sha256(optimizer.second),
          step: optimizer.step, moments: optimizer.second.filter(value => value > 0).length,
        };
      }
      const counts = { strategic: 0, tactical: 0 };
      if (${examples}) {
        const { manifest, results } = ${JSON.stringify(run)};
        for (const result of results) {
          const experience = await read(result.digest);
          if (!experience) return null;
          const episode = await readCampaignExperience(experience, manifest, result);
          if (!episode.summary.truncated) counts.strategic += episode.strategic.length;
          counts.tactical += episode.tactical.reduce((sum, combat) => sum + (combat.frames?.length ?? 0), 0);
        }
      }
      return { hash: await sha256(bytes), bytes: bytes.byteLength, ...details, counts };
    } finally {
      db.close();
    }
  })()`);
}

async function checkWideCampaign(evaluate, tab) {
  return evaluate(tab, `(async () => {
    const { campaignSchemaFor, decodeCampaignModel, freshCampaignModel } = await import("/campaign_model.mjs");
    const { readCampaignExperience } = await import("/campaign_experience.mjs");
    const { TacticalExperience } = await import("/tactical_experience.mjs");
    const { ReplayWorker } = await import("/replay.mjs");
    const { sha256 } = await import("/blobs.mjs");
    const manifest = {
      id: "wide:1", series_id: "wide", round: 1, phase: "train", workload: "campaign_self_play", character: "all",
      width: 32, heads: 4, layers: 2, learning_rate: 0.001, ascension: 13,
      start_seed: 101, chunk_size: 1, chunk_count: 1, simulations: 4, tactical_replay_rounds: 3,
    };
    const schema = campaignSchemaFor(manifest);
    const model = freshCampaignModel(manifest.start_seed, schema);
    manifest.model_revision = await sha256(model);
    const experience = new TacticalExperience();
    const inspector = new ReplayWorker();
    const trainer = new Worker("/train_worker.mjs", { type: "module" });
    try {
      const { bytes, summary } = await experience.run(0, manifest, 0, model);
      const result = { chunk_index: 0, digest: await sha256(bytes), summary };
      const trained = await new Promise((resolve, reject) => {
        trainer.onerror = (event) => reject(new Error(event.message));
        trainer.onmessage = ({ data }) => {
          if (data.error) reject(new Error(data.error));
          else if (data.bytes) resolve(data);
        };
        trainer.postMessage({ model, chunks: [{ bytes, manifest, result }], seed: manifest.start_seed, manifest });
      });
      const revision = decodeCampaignModel(trained.bytes, schema);
      const evaluation = {
        ...manifest, id: "wide:1:eval", phase: "eval", start_seed: 1_000_000, model_revision: await sha256(trained.bytes),
      };
      const first = await experience.run(0, evaluation, 0, trained.bytes);
      const other = freshCampaignModel(101);
      await experience.run(0, {
        ...evaluation, id: "default:1:eval", series_id: "default", width: 16, heads: 2, layers: 1,
        ascension: 0, model_revision: await sha256(other),
      }, 0, other);
      const highSims = {
        ...evaluation, id: "high-sims:1:eval", start_seed: 1_000_007, simulations: 16,
        width: 16, heads: 2, layers: 1, ascension: 0, model_revision: await sha256(other),
      };
      const high = await experience.run(0, highSims, 0, other);
      const highDigest = await sha256(high.bytes);
      const highResult = { chunk_index: 0, digest: highDigest, summary: high.summary };
      const highBlobs = new Map([[highDigest, high.bytes], [highSims.model_revision, other]]);
      const highRead = async (key) => highBlobs.get(key);
      const highPlayback = await inspector.inspect(highSims, highResult, highSims.start_seed, highRead);
      const highAudit = await inspector.inspect(highSims, highResult, highSims.start_seed, highRead, { mode: "verify" });
      const second = await experience.run(0, evaluation, 0, trained.bytes);
      const digest = await sha256(first.bytes);
      if (digest !== await sha256(second.bytes)) throw new Error("Wide campaign evaluation was not deterministic");
      const blobs = new Map([[digest, first.bytes], [evaluation.model_revision, trained.bytes]]);
      const completed = { chunk_index: 0, digest, summary: first.summary };
      const episode = await readCampaignExperience(first.bytes, evaluation, completed);
      const greedy = !episode.summary.truncated && episode.strategic.every((row) => row[2] === 1) &&
        episode.tactical.every(({ frames }) => frames.every(([, policy, selected]) =>
          policy[selected] === Math.max(...policy)));
      const read = async (key) => blobs.get(key);
      const playback = await inspector.inspect(evaluation, completed, evaluation.start_seed, read);
      const audit = await inspector.inspect(evaluation, completed, evaluation.start_seed, read, { mode: "verify" });
      return {
        playback, audit, greedy, highPlayback, highAudit, highSummary: high.summary,
        strategicStep: revision.strategic.optimizer.step, tacticalStep: revision.tactical.optimizer.step,
      };
    } finally {
      inspector.close();
      trainer.terminate();
      experience.close();
    }
  })()`);
}

async function checkTrendsConcurrency(devtools, origin, { manifest, training }) {
  const fixtureRoom = "trends-backlog";
  const count = 50;
  const keys = await crypto.subtle.generateKey("Ed25519", true, ["sign", "verify"]);
  const pin = toHex(await crypto.subtle.exportKey("raw", keys.publicKey));
  const fixtures = await Promise.all(Array.from({ length: count }, async (_, index) => {
    const series_id = `backlog-${index}`;
    const id = `${series_id}:1`;
    const rollup = JSON.stringify({ version: 1, by_character: {}, testIndex: index });
    const analytics_revision = createHash("sha256").update(rollup).digest("hex");
    return {
      rollup,
      messages: [
        await signAdmin(otpControlVm, "manifest", { ...manifest, id, series_id, rounds: 1 }, fixtureRoom, keys.privateKey),
        await signAdmin(otpControlVm, "training", { ...training, manifest_id: id, analytics_revision }, fixtureRoom, keys.privateKey),
      ],
    };
  }));
  const { browserContextId } = await devtools.call("Target.createBrowserContext");
  try {
    const tab = await devtools.open(`${origin}/?room=${fixtureRoom}&admin=${pin}`, `(async () => {
      const { LocalStore } = await import("/test-local-store.mjs");
      const store = new LocalStore(${JSON.stringify({ room: fixtureRoom, publicHex: pin, engineVersion: manifest.engine_version })});
      const fixtures = ${JSON.stringify(fixtures)};
      const encoder = new TextEncoder();
      for (const { rollup } of fixtures) await store.putBlob(encoder.encode(rollup));
      await store.persist(fixtures.flatMap(({ messages }) => messages));

      // Hold only analytics reads, after IndexedDB has returned the bytes.
      const digest = SubtleCrypto.prototype.digest;
      const held = Promise.withResolvers();
      const calls = window.analyticsCalls = { started: 0, active: 0, peak: 0 };
      window.releaseAnalytics = held.resolve;
      SubtleCrypto.prototype.digest = async function (algorithm, bytes) {
        if (bytes.byteLength > 100 || !new TextDecoder().decode(bytes).includes('"testIndex":')) {
          return digest.call(this, algorithm, bytes);
        }
        calls.started++;
        calls.peak = Math.max(calls.peak, ++calls.active);
        try {
          await held.promise;
          return await digest.call(this, algorithm, bytes);
        } finally {
          calls.active--;
        }
      };
    })()`, { browserContextId });
    const evaluate = (expression) => devtools.evaluate(tab.sessionId, expression);
    await waitFor(() => evaluate(`swarmStatus().joined && swarmStatus().experiments.length === ${count}`),
      "the control peer restores the analytics backlog");
    await evaluate('document.querySelector("#show-insights").click()');
    await waitFor(() => evaluate("analyticsCalls.started >= 4"), "the first four analytics requests start");
    assert.deepEqual(await evaluate("analyticsCalls"), { started: 4, active: 4, peak: 4 });
    await evaluate('document.querySelector("#show-swarm").click()');
    await evaluate('document.querySelector("#show-insights").click()');
    assert.deepEqual(await evaluate("analyticsCalls"), { started: 4, active: 4, peak: 4 });
    await evaluate("releaseAnalytics()");
    await waitFor(() => evaluate(`document.querySelector("#trends-status")?.textContent.includes("${count}/${count} rounds loaded")`),
      "Trends drains the analytics backlog");
    assert.deepEqual(await evaluate("analyticsCalls"), { started: count, active: 0, peak: 4 });
  } finally {
    await devtools.call("Target.disposeBrowserContext", { browserContextId });
  }
}

async function checkTrends(devtools, origin, pin, rounds) {
  const scratch = await mkdtemp(join(tmpdir(), "spire-trends-"));
  const { browserContextId } = await devtools.call("Target.createBrowserContext");
  try {
    const url = `${origin}/control.html?room=${room}&admin=${pin}`;
    const phone = await devtools.open(url, undefined, {
      browserContextId, mobile: true, init: `(${instrument.toString()})(true)`,
    });
    const evaluate = (expression) => devtools.evaluate(phone.sessionId, expression);
    const click = (id) => evaluate(`document.querySelector("#${id}").click()`);
    const choose = (id, value, event = "change") => evaluate(`(() => {
      const input = document.querySelector("#${id}");
      input.value = ${JSON.stringify(value)};
      input.dispatchEvent(new Event("${event}", { bubbles: true }));
    })()`);
    const digests = rounds.map(({ training }) => training.analytics_revision);
    const analyticsRequests = () => evaluate(`Object.fromEntries(Object.entries(campaignEvidence.requested)
      .filter(([digest]) => ${JSON.stringify(digests)}.includes(digest)))`);
    await waitFor(async () => {
      const [status] = await reports(devtools, [phone]);
      const trained = status.experiments.filter(({ training }) => training);
      return status.connected === 2 && trained.length === 2 &&
        trained.every(({ manifest, results }) => results.length === manifest.chunk_count);
    }, "the mobile control peer receives both signed training reports");
    assert.deepEqual(await analyticsRequests(), {});

    await click("show-insights");
    await waitFor(() => evaluate(`document.querySelector("#trends-status")?.textContent.includes("2/2 rounds loaded") &&
      document.querySelector('table[aria-label="Cards"] tbody th[title]')?.textContent &&
      document.querySelector('table[aria-label="Top Run-Enders"] tbody th[title]')?.textContent`), "Trends completes both rollup transfers");
    assert.equal(await evaluate(`document.querySelector('[data-trend="runs"]').textContent`), "4");
    assert.equal(await evaluate(`(() => {
      const table = document.querySelector('table[aria-label="Cards"]');
      return window.innerWidth === 390 && document.documentElement.scrollWidth === 390 &&
        table.parentElement.scrollWidth > table.parentElement.clientWidth;
    })()`), true);
    const requests = await analyticsRequests();
    assert.deepEqual(Object.keys(requests).sort(), digests.toSorted());
    assert(digests.every((digest) => requests[digest] > 0));

    await choose("trends-series", rounds[0].manifest.series_id);
    await choose("trends-character", "ironclad");
    assert.equal(await evaluate(`document.querySelector('[data-trend="runs"]').textContent`), "1");
    await choose("trends-character", "all");
    await choose("trends-min-offers", "999", "input");
    assert.equal(await evaluate(`document.querySelector('table[aria-label="Cards"]') === null`), true);
    await choose("trends-min-offers", "1", "input");
    await evaluate(`[...document.querySelectorAll('table[aria-label="Cards"] th button')]
      .find((button) => button.textContent.trim() === "Offered").click()`);
    assert.match(await evaluate(`document.querySelector('table[aria-label="Cards"] th[aria-sort="descending"]').textContent`), /Offered/);
    await choose("trends-search", "no-such-catalog-entry", "input");
    assert.equal(await evaluate(`!document.querySelector('table[aria-label="Cards"], table[aria-label="Relics"]')`), true);
    await choose("trends-search", "", "input");
    assert.equal(await evaluate(`(() => {
      const button = document.querySelector('table[aria-label="Top Run-Enders"] thead th:first-child button');
      if (button.getBoundingClientRect().height < 44) return false;
      button.click();
      return true;
    })()`), true);
    assert.equal(await evaluate(`document.querySelector('table[aria-label="Top Run-Enders"] thead th:first-child')
      .getAttribute("aria-sort")`), "ascending");
    assert.deepEqual(await analyticsRequests(), requests);
    const markdown = await evaluate(`(async () => {
      const copied = Promise.withResolvers();
      Object.defineProperty(navigator, "clipboard", { value: { writeText: async (text) => copied.resolve(text) } });
      document.querySelector("#trends-copy").click();
      return await copied.promise;
    })()`);
    assert.match(markdown, /### Decision & Pathing Mix[\s\S]+- Total Runs: 4/);
    assert.match(markdown, /### Cards[\s\S]+\| Card \| Pick Rate/);
    assert.match(markdown, /### Top Run-Enders[\s\S]+\| Encounter \| Deaths \| % of losses/);

    await devtools.call("Browser.setDownloadBehavior", { behavior: "allow", downloadPath: scratch, browserContextId });
    await click("trends-export");
    const json = await waitFor(async () => {
      try {
        return JSON.parse(await readFile(join(scratch, "campaign-trends-a0.json"), "utf8"));
      } catch (error) {
        if (error.code === "ENOENT") return false;
        throw error;
      }
    }, "the phone downloads the filtered Trends JSON");
    assert.equal(json.filters.series, rounds[0].manifest.series_id);
    assert.equal(json.filters.sortBy, "offered");
    assert.equal(json.roundsLoaded, 2);
    assert.equal(json.mix.runs, 4);
    assert(json.cards.length > 0 && json.cards[0].offered >= json.cards.at(-1).offered);
    assert(json.runEnders.length > 0 && json.runEnders[0].lossShare > 0);
    assert.equal(await evaluate('document.querySelector("#trends-status").parentElement.textContent.includes("Insights copied.")'), true);
    await choose("trends-character", "ironclad");
    assert.equal(await evaluate('document.querySelector("#trends-status").parentElement.textContent.includes("Insights copied.")'), false);

    await click("show-swarm");
    await click("show-insights");
    assert.match(await evaluate('document.querySelector("#trends-status").textContent'), /1\/1 rounds loaded/);
    assert.equal(await evaluate('document.querySelector("#trends-character").value'), "ironclad");
    await choose("trends-character", "all");
    assert.match(await evaluate('document.querySelector("#trends-status").textContent'), /2\/2 rounds loaded/);
    assert.deepEqual(await analyticsRequests(), requests);
    assert.equal(await evaluate(`campaignEvidence.workerBoots === 0 && swarmStatus().workers === 0 &&
      swarmStatus().otpReady && performance.getEntriesByType("resource")
        .every(({ name }) => !new URL(name).pathname.includes("/rust_wasm/"))`), true);
    return { rounds: json.roundsLoaded, runs: json.mix.runs, rollupRequests: Object.keys(requests).length, workerBoots: 0 };
  } finally {
    await devtools.call("Target.disposeBrowserContext", { browserContextId });
    await rm(scratch, { recursive: true, force: true });
  }
}

async function verify(devtools, browser, origin) {
  const launchTime = performance.now();
  const init = `(${instrument.toString()})()`;
  const { browserContextId } = await devtools.call("Target.createBrowserContext");
  const admin = await devtools.open(`${origin}/?room=${room}&workers=2`, undefined, { init });
  const evaluate = (tab, expression) => devtools.evaluate(tab.sessionId, expression);
  try {
    await evaluate(admin, 'document.querySelector("#show-swarm").click()');
    const invite = await waitFor(async () => {
      const [status] = await reports(devtools, [admin]);
      if (!status.joined || !status.canSign) return false;
      await evaluate(admin, 'document.querySelector("#invite").click()');
      return evaluate(admin, 'document.querySelector("#invite-url")?.value');
    }, "storage-off invite");
    const peerUrl = new URL(invite);
    peerUrl.searchParams.set("workers", "2");
    const peer = await devtools.open(peerUrl.href, undefined, { browserContextId, init });
    const tabs = [admin, peer];
    await evaluate(admin, 'document.querySelector("#start-contributing").click()');
    await waitFor(async () => (await reports(devtools, tabs)).every(({ activeWorkers, connected }) =>
      activeWorkers === 4 && connected === 1), "two compute peers");

    await evaluate(admin, 'document.querySelector("#show-insights").click()');
    assert.match(await evaluate(admin, 'document.querySelector("main .empty").textContent'), /Create an experiment/);
    assert.equal(await evaluate(admin, '!!document.querySelector(".research-lead canvas")'), false);
    await evaluate(admin, 'document.querySelector("#show-experiments").click()');
    await evaluate(admin, 'document.querySelector("#new-experiment").click()');
    const fields = `[
      ...["rounds", "runs", "simulations"].map(id => document.getElementById(id).value),
      document.querySelector('input[name="launch_mode"]:checked').value,
      document.querySelector("#starting") === null,
    ]`;
    assert.deepEqual(await evaluate(admin, fields), ["3", "8", "4", "fresh", true]);
    assert.equal(await evaluate(admin, 'document.querySelector("#rounds").max'), "200");
    assert.equal(await evaluate(admin, 'document.querySelector("#eval-runs").valueAsNumber'), 8);
    assert.deepEqual(await evaluate(admin, `Array.from(document.querySelectorAll("#experiment input[name=character]"),
      ({ value, labels }) => [value, labels[0].textContent.trim()])`), [
      ["all", "All four"], ["ironclad", "Ironclad"], ["silent", "Silent"], ["defect", "Defect"], ["watcher", "Watcher"],
    ]);
    assert.equal(await evaluate(admin, 'document.querySelector("input[name=character]:checked").value'), "all");
    const started = performance.now();
    await evaluate(admin, `(() => {
      document.querySelector("#rounds").value = 2;
      document.querySelector("#runs").value = ${runs};
      document.querySelector("#eval-runs").value = 16;
      document.querySelector("#experiment").requestSubmit();
    })()`);

    const [a, b] = await waitFor(async () => {
      const states = await reports(devtools, tabs);
      for (const { experiments } of states) for (const run of experiments) {
        if (run.trainingError) throw new Error(run.trainingError);
      }
      return states.every(({ experiments }) => experiments.length === 4 &&
        experiments.every(({ manifest, results, training }) => manifest.phase === "eval"
          ? results.length === manifest.eval_runs && !training
          : results.length === runs && training)) && states.map(splitPhases);
    }, "two completed campaign rounds and both learning reports", 290_000);
    const learnMs = performance.now() - started;
    assert.equal(a.rejected + b.rejected, 0);
    const pin = a.publicKey;
    const authority = await pinAuthority(room, pin);
    // A duplicate can arrive first from different peers. The chunk digest and
    // summary must converge even when the local attribution differs.
    const sorted = (results) => results.map(({ peer_id: _, ...result }) => result)
      .sort((left, right) => left.chunk_index - right.chunk_index);
    const [first, second] = a.experiments;
    const trends = await checkTrends(devtools, origin, pin, [first, second]);
    await checkTrendsConcurrency(devtools, origin, first);
    assert.equal(second.manifest.model_revision, first.training.model_revision);
    let tacticalReplay = 0;
    let previous = await inspectCache(evaluate, admin, pin, first, first.manifest.model_revision, false);
    assert.equal(previous.strategic.step + previous.tactical.step, 0);
    const roundReports = [];

    assert.equal(a.evaluations.length, 2);
    for (const { manifest, results } of a.evaluations) {
      const train = a.experiments.find((run) => run.manifest.round === manifest.round);
      const peer = b.evaluations.find((run) => run.manifest.id === manifest.id);
      assert.equal(manifest.id, await otpEvalId(train.manifest.series_id, train.manifest.round));
      assert.equal(manifest.model_revision, train.training.model_revision);
      assert.equal(manifest.start_seed, 1_000_000);
      assert.equal(manifest.eval_runs, 16);
      assert(manifest.created_at >= train.training.completed_at);
      assert(train.training.completed_at >= train.manifest.created_at);
      assert.deepEqual(manifest, peer.manifest);
      assert.deepEqual(sorted(results), sorted(peer.results));
      await verifyAdminMessage(otpControlVm, manifest, authority);
    }

    for (const [i, run] of a.experiments.entries()) {
      const { manifest, training, results } = run;
      assert.equal(manifest.workload, "campaign_self_play");
      assert.equal(manifest.round, i + 1);
      assert.equal(manifest.simulations, 4);
      assert.equal(manifest.character, "all");
      assert.equal(manifest.strategic_replay_rounds, 1);
      assert.equal(manifest.tactical_replay_rounds, 3);
      assert.deepEqual(manifest, b.experiments[i].manifest);
      assert.deepEqual(training, b.experiments[i].training);
      assert.deepEqual(sorted(results), sorted(b.experiments[i].results));
      await verifyAdminMessage(otpControlVm, manifest, authority);
      await verifyAdminMessage(otpControlVm, training, authority);
      assert.match(training.analytics_revision, /^[0-9a-f]{64}$/);
      await assert.rejects(verifyAdminMessage(otpControlVm, {
        ...training, analytics_revision: training.analytics_revision.replace(/^./, (digit) => digit === "0" ? "1" : "0"),
      }, authority), /invalid_admin_signature/);
      const { hash, rollup } = await evaluate(peer,
        `window.campaignEvidence.fetchAnalytics(${JSON.stringify(training.analytics_revision)})`);
      assert.equal(hash, training.analytics_revision);
      assert.equal(rollup.version, 1);
      const expected = {};
      for (const { chunk_index, summary } of results) {
        const character = ["ironclad", "silent", "defect", "watcher"][(manifest.start_seed + chunk_index) % 4];
        const counts = expected[character] ??= { runs: 0, wins: 0, floors: 0 };
        counts.runs++;
        counts.wins += summary.wins;
        counts.floors += summary.total_floors;
      }
      assert.deepEqual(Object.fromEntries(Object.entries(rollup.by_character).map(([character, { runs, wins, floors }]) =>
        [character, { runs, wins, floors }])), expected);
      assert((await evaluate(admin, "window.campaignEvidence.sent"))[training.analytics_revision] > 0);
      const revision = await inspectCache(evaluate, admin, pin, run, training.model_revision, true);
      const replica = await waitFor(() => inspectCache(
        evaluate, peer, pin, run, training.model_revision, false), "dual-brain revision in peer IndexedDB");
      assert.deepEqual({ ...revision, counts: replica.counts }, replica);
      assert.equal(revision.hash, training.model_revision);
      assert.notEqual(revision.hash, manifest.model_revision);
      tacticalReplay += revision.counts.tactical;
      assert.equal(training.strategic_examples, revision.counts.strategic);
      assert.equal(training.examples, tacticalReplay);
      for (const [brain, examples, step] of [
        ["strategic", training.strategic_examples, training.strategic_optimizer_steps],
        ["tactical", training.examples, training.optimizer_steps],
      ]) {
        assert.equal(revision[brain].step, step);
        assert.equal(step, previous[brain].step + 3 * Math.ceil(examples / 16));
        for (const key of ["weights", "first", "second"]) assert.notEqual(revision[brain][key], previous[brain][key]);
        assert(revision[brain].moments > 0);
      }
      const stat = (key) => results.reduce((total, { summary }) => total + summary[key], 0);
      roundReports.push({
        round: manifest.round, wins: stat("wins"), losses: stat("losses"), truncated: stat("truncated"),
        actII: stat("act_ii"), actIII: stat("act_iii"), meanFloors: stat("total_floors") / runs,
        strategicLoss: training.strategic_epochs.at(-1)[0], tacticalLoss: training.epochs.at(-1)[0],
        strategicExamples: training.strategic_examples, tacticalExamples: training.examples,
        strategicStep: revision.strategic.step, tacticalStep: revision.tactical.step,
        modelBytes: revision.bytes,
      });
      previous = revision;
    }

    assert.equal(await evaluate(peer, '!!document.querySelector("#contributor-view")'), true);
    for (const tab of [admin]) {
      assert.equal(await evaluate(tab, 'document.querySelector("#chart-source").value'), "eval");
      await evaluate(tab, 'document.getElementById("comparison-title").click()');
      assert.match(await evaluate(tab, 'document.querySelector("[data-series]").textContent'), /Mean Floors.*Act II.*Act III.*Win/s);
      await evaluate(tab, `(() => {
        const select = document.querySelector("#chart-source");
        select.value = "training";
        select.dispatchEvent(new Event("change", { bubbles: true }));
      })()`);
      assert.deepEqual(await evaluate(tab, '[...document.querySelector("#chart-metric").options].map(option => option.label)'),
        ["Mean Floors", "Act II %", "Act III %", "Win %", "Mean Combat HP", "Mean Deck Size", "Strategic loss", "Tactical loss"]);
      for (const metric of ["strategic_loss", "tactical_loss"]) {
        await evaluate(tab, `(() => {
          const select = document.querySelector("#chart-metric");
          select.value = "${metric}";
          select.dispatchEvent(new Event("change", { bubbles: true }));
        })()`);
      }
      await waitFor(() => evaluate(tab, `["Strategic loss", "Tactical loss", "Cumulative Runs"]
        .every(label => campaignEvidence.chartText.some(text => text.startsWith(label)))`),
      "both rounds and both losses drawn in Progress Across Runs");
      assert.match(await evaluate(tab, 'document.querySelector("[data-experiment-series] .notebook-result").textContent'),
        /mean floors.*Eval R2/s);
      assert.match(await evaluate(tab, 'document.querySelector("[data-series]").textContent'), /Strategic loss.*Tactical loss/s);
      await evaluate(tab, 'document.querySelector("[data-experiment-series] [aria-expanded=false]").click()');
      assert.equal(await evaluate(tab, 'document.querySelectorAll("[data-experiment-series] [data-experiment]").length'), 4);
    }
    const [originEvidence, peerEvidence] = await Promise.all(tabs.map((tab) => evaluate(tab, "campaignEvidence")));
    assert.equal(originEvidence.workers, 2);
    assert.equal(peerEvidence.workers, 0);
    assert.equal(originEvidence.epochs.length, 12);
    assert(originEvidence.sent[second.manifest.id] > 0);
    assert(originEvidence.sent[second.manifest.model_revision] > 1);
    const trainingResults = a.experiments.flatMap(({ results }) => results);
    assert.deepEqual(new Set(trainingResults.map(({ peer_id }) => peer_id)), new Set([a.peerId, b.peerId]));
    assert(trainingResults.some(({ digest }) => peerEvidence.sent[digest] > 0));

    assert(second.elapsedSeconds > 0);
    await evaluate(admin, selectExperiment(second.manifest.id));
    const copiedSummary = await evaluate(admin, `(() => {
      let copied;
      Object.defineProperty(navigator, "clipboard", {
        value: { writeText: async (text) => { copied = text; } },
      });
      document.querySelector("#copy-summary").click();
      return copied;
    })()`);
    assert(copiedSummary.includes(`- Elapsed sims/s: ${(runs / second.elapsedSeconds).toPrecision(3)}\n`));
    assert(copiedSummary.includes(`- Strategic loss: ${second.training.strategic_epochs.at(-1)[0].toFixed(4)}\n`));
    assert(await evaluate(admin, 'document.querySelector("section[aria-labelledby=round-actions-title] [data-extend-series]") !== null'));
    await evaluate(admin, '[...document.querySelectorAll("button")].find(button => button.textContent.includes("All experiments")).click()');

    await evaluate(admin, `(() => {
      const source = document.querySelector("#chart-source");
      source.value = "eval";
      source.dispatchEvent(new Event("change", { bubbles: true }));
      const form = document.querySelector("[data-experiment-series] [data-extend-series]");
      form.elements.extraRounds.value = "1";
      form.requestSubmit();
    })()`);
    const thirdId = await otpRoundId(second.manifest.series_id, 3);
    const thirdEvalId = await otpEvalId(second.manifest.series_id, 3);
    const [[third, thirdEval], [peerThird, peerThirdEval]] = await waitFor(async () => {
      const states = await reports(devtools, tabs);
      const extension = states.map(({ experiments }) => [
        experiments.find(({ manifest }) => manifest.id === thirdId),
        experiments.find(({ manifest }) => manifest.id === thirdEvalId),
      ]);
      for (const [train] of extension) if (train?.trainingError) throw new Error(train.trainingError);
      const error = await evaluate(admin, 'document.querySelector("[data-extend-series] + [role=alert]")?.textContent');
      if (error) throw new Error(error);
      return extension.every(([train, evaluation]) => train?.training &&
        evaluation?.results.length === evaluation?.manifest.eval_runs && evaluation) && extension;
    }, "Round 3 trains and evaluates on both peers", 290_000);
    const { signature: _previousSignature, created_at: _previousTime, ...secondSettings } = second.manifest;
    const { signature: _signature, created_at: _time, ...thirdSettings } = third.manifest;
    assert.deepEqual(thirdSettings, {
      ...secondSettings, id: thirdId, round: 3, rounds: 3, start_seed: second.manifest.start_seed + runs,
      model_revision: second.training.model_revision,
    });
    assert.equal(third.results.length, runs);
    assert(third.training.optimizer_steps > second.training.optimizer_steps);
    assert.equal(thirdEval.manifest.model_revision, third.training.model_revision);
    assert.equal(thirdEval.manifest.start_seed, second.manifest.eval_start_seed);
    assert.deepEqual(peerThird.training, third.training);
    assert.deepEqual(sorted(peerThirdEval.results), sorted(thirdEval.results));
    await verifyAdminMessage(otpControlVm, third.manifest, authority);
    await verifyAdminMessage(otpControlVm, third.training, authority);
    await verifyAdminMessage(otpControlVm, thirdEval.manifest, authority);
    await waitFor(() => evaluate(admin, `
      document.querySelectorAll("[data-experiment-series]").length === 1 &&
      document.querySelector(".round-track").textContent.includes("3 of 3 rounds trained") &&
      document.querySelector(".notebook-result").textContent.includes("Eval R3") &&
      campaignEvidence.chartPoints?.size === 3
    `), "all three held-out eval points on the same series chart");

    const pairedReplay = await checkPairedEvaluation(devtools, admin, [...a.evaluations, thirdEval].sort(
      (left, right) => left.manifest.round - right.manifest.round,
    ));

    const chunk = second.results.find(({ chunk_index }) => chunk_index === 0);
    peerUrl.searchParams.delete("mode");
    const inspector = chunk.peer_id === a.peerId ? await devtools.open(peerUrl.href, undefined, { browserContextId }) : admin;
    const seed = second.manifest.start_seed + chunk.chunk_index;
    await waitFor(() => evaluate(inspector, selectExperiment(second.manifest.id)), "inspector can open the completed campaign round");
    const selector = `[aria-label="Replay seed ${seed}"]`;
    const cold = await inspectorPlayback(evaluate, inspector, selector, second.manifest.model_revision);
    await evaluate(inspector, '[...document.querySelectorAll(".inspector-floor button")].at(-1).click()');
    const warm = await inspectorPlayback(evaluate, inspector, "#inspector-replay", second.manifest.model_revision);
    for (const playback of [cold, warm]) {
      assert.equal(playback.verification, "Replayed from recorded actions");
      assert.equal(playback.modelReads, 0);
    }
    assert.deepEqual(cold.calls, ["playback"]);
    assert.deepEqual(warm.calls, [], "restarting the same seed reuses its verified recorded trace");
    assert.equal(await evaluate(inspector, 'document.querySelector(".inspector-floor button").getAttribute("aria-current")'), "step");
    const coldBudget = inspector === admin ? 1_000 : 3_500;
    assert(
      cold.workerMs <= 1_000 && cold.elapsed <= coldBudget,
      `Cold campaign playback took ${cold.elapsed.toFixed(0)} ms (${cold.workerMs.toFixed(0)} ms in the worker)`,
    );
    assert(warm.elapsed <= 300, `Warm campaign playback took ${warm.elapsed.toFixed(0)} ms (${warm.workerMs.toFixed(0)} ms in the worker)`);

    await evaluate(inspector, `(() => {
      const speed = document.querySelector("#inspector-speed");
      speed.value = "4";
      speed.dispatchEvent(new Event("change", { bubbles: true }));
      document.querySelector("#inspector-play").click();
    })()`);
    await waitFor(() => evaluate(inspector, 'document.querySelector("#inspector-scrubber").valueAsNumber >= 2'), "automatic playback advances");
    await evaluate(inspector, 'document.querySelector("#inspector-play").click()');
    const paused = await evaluate(inspector, 'document.querySelector("#inspector-scrubber").valueAsNumber');
    await new Promise((resolve) => setTimeout(resolve, 400));
    assert.equal(await evaluate(inspector, 'document.querySelector("#inspector-scrubber").valueAsNumber'), paused);
    await evaluate(inspector, 'document.querySelector("#inspector-step-back").click()');
    assert.equal(await evaluate(inspector, 'document.querySelector("#inspector-scrubber").valueAsNumber'), paused - 1);

    assert.equal(await evaluate(inspector, `(async () => {
      const scrubber = document.querySelector("#inspector-scrubber");
      const title = document.querySelector("#inspector-title");
      const press = (target, key) => target.dispatchEvent(new KeyboardEvent("keydown", { key, bubbles: true, cancelable: true }));
      press(title, "Home");
      await Promise.resolve();
      if (scrubber.valueAsNumber !== 0) return false;
      press(title, "ArrowRight");
      await Promise.resolve();
      if (scrubber.valueAsNumber !== 1 || !press(scrubber, "ArrowRight")) return false;
      press(title, "End");
      await Promise.resolve();
      return scrubber.value === scrubber.max && document.querySelector("#inspector-play").disabled;
    })()`), true);

    const played = await evaluate(inspector, `(() => {
      const readFloors = window.readInspectorFloors = () =>
        [...document.querySelectorAll(".inspector-floor")].map((card) => ({
          heading: card.querySelector("button").getAttribute("aria-label"),
          text: card.textContent,
          combat: card.querySelector("[data-floor-combat]")?.textContent.trim() ?? null,
        }));
      const readSummary = window.readInspectorSummary = () => ({
        floors: readFloors(),
        outcome: document.querySelector("#inspector-summary").dataset.outcome,
        hp: Number(document.querySelector("#inspector-hp").textContent.split("/")[0]),
        decisions: Number(document.querySelector("#inspector-decisions").textContent),
        acts: Number(document.querySelector("#inspector-acts").textContent),
        deck: document.querySelector('#inspector-summary details summary').textContent.trim(),
        relics: [...document.querySelectorAll('ul[aria-label="Final relics"] li')].map(item => item.textContent),
      });
      return readSummary();
    })()`);
    await evaluate(inspector, `(() => {
      const observer = new MutationObserver(() => {
        const inspector = document.querySelector("#run-inspector");
        if (!inspector?.querySelector("[role=status]") || !inspector.querySelector(".inspector-floor")) return;
        observer.disconnect();
        inspector.querySelector("button").click();
      });
      observer.observe(document.body, { childList: true, subtree: true });
      if (document.querySelector("#replay-drawer").hidden) document.querySelector(".summary-toggle").click();
      document.querySelector("#inspector-verify-model").click();
    })()`);
    await waitFor(() => evaluate(inspector, '!document.querySelector("#run-inspector")'),
      "closing the inspector cancels live model verification", 60_000);
    const reopened = await inspectorPlayback(evaluate, inspector, selector, second.manifest.model_revision);
    assert.equal(reopened.verification, "Replayed from recorded actions");
    assert.deepEqual(reopened.calls, ["playback"], "reopening the workspace performs a fresh worker replay");
    assert.equal(reopened.modelReads, 0);
    await evaluate(inspector, `(() => {
      const updates = window.inspectorUpdates = [];
      const observer = new MutationObserver(() => {
        const status = document.querySelector("#run-inspector [role=status]");
        const count = Number(status?.dataset.auditedFloors ?? 0);
        if (document.querySelector("#inspector-verification")?.textContent === "Verified against campaign experience") observer.disconnect();
        if (count > (updates.at(-1)?.count ?? 0)) {
          updates.push({ progress: status.textContent.trim(), count });
        }
      });
      observer.observe(document.body, { childList: true, characterData: true, subtree: true });
      if (document.querySelector("#replay-drawer").hidden) document.querySelector(".summary-toggle").click();
      document.querySelector("#inspector-verify-model").click();
    })()`);
    await waitFor(() => evaluate(inspector, `(() => {
      const error = document.querySelector("#run-inspector [role=alert]")?.textContent;
      if (error) throw new Error(error);
      return document.querySelector("#inspector-verification")?.textContent === "Verified against campaign experience" &&
        Boolean(document.querySelector("#inspector-timeline"));
    })()`), "Round 2 replay over a verified experience record", 60_000);
    const replay = await evaluate(inspector, "({ ...window.readInspectorSummary(), updates: window.inspectorUpdates })");
    const { updates, ...verified } = replay;
    assert.deepEqual(verified, played);
    assert(replay.updates.length >= 2, "multiple floor updates render before the verified summary");
    assert(replay.updates.some(({ progress }) =>
      progress.startsWith(`Auditing seed ${seed} · Act `) && /[1-9][0-9]* turns?$/.test(progress)),
      "live audit progress includes recorded combat turns");
    assert(replay.updates.every(({ count }) => count <= replay.floors.length));
    assert.deepEqual([replay.outcome, replay.hp, replay.decisions, replay.acts], [
      chunk.summary.wins ? "won" : chunk.summary.losses ? "lost" : "capped",
      chunk.summary.hp, chunk.summary.decisions, 1 + chunk.summary.act_ii + chunk.summary.act_iii,
    ]);
    assert.match(replay.deck, /Final deck · [1-9][0-9]*/);
    assert(replay.relics.length > 0);

    await evaluate(inspector, 'document.querySelector("#run-inspector button").click()');
    await devtools.setMobileViewport(inspector, true);
    const mobile = await inspectorPlayback(evaluate, inspector, selector, second.manifest.model_revision);
    assert.equal(mobile.verification, "Replayed from recorded actions");
    assert.deepEqual(mobile.calls, ["playback"]);
    assert.equal(mobile.modelReads, 0);
    assert.deepEqual(await mobileInspectorLayout(evaluate, inspector), {
      viewport: [390, 844], bounds: [0, 0, 390, 844], overflow: false, deckVisible: true, controlsVisible: true,
    });
    await evaluate(inspector, `(() => {
      document.querySelector('[aria-label="Close run details"]').click();
      document.querySelector("[data-floor-combat]").closest("button").click();
    })()`);
    const initialFloor = await evaluate(inspector, 'document.querySelector("#inspector-location").textContent');
    assert.match(initialFloor, /^Act I · Floor /);
    await evaluate(inspector, `(() => {
      const scrubber = document.querySelector("#inspector-scrubber");
      scrubber.value = scrubber.max;
      scrubber.dispatchEvent(new Event("input", { bubbles: true }));
    })()`);
    assert.notEqual(await evaluate(inspector, 'document.querySelector("#inspector-location").textContent'), initialFloor);
    await evaluate(inspector, 'document.querySelector(".summary-toggle").click(); document.querySelector("#inspector-verify-model").click()');
    await waitFor(() => evaluate(inspector, `(() => {
      const error = document.querySelector("#run-inspector [role=alert]")?.textContent;
      if (error) throw new Error(error);
      return document.querySelector("#inspector-verification")?.textContent === "Verified against campaign experience";
    })()`), "model audit completes in the mobile Run Inspector", 60_000);
    assert.deepEqual(await evaluate(inspector, "window.readInspectorSummary()"), played);

    await evaluate(inspector, 'document.querySelector("#run-inspector button").click()');
    await devtools.setMobileViewport(inspector, false);
    if (inspector === admin) {
      await evaluate(admin, '[...document.querySelectorAll("button")].find(button => button.textContent.includes("All experiments")).click()');
    }
    await evaluate(admin, 'document.querySelector("#new-experiment").click()');
    assert.deepEqual(await evaluate(admin, fields), ["3", "8", "4", "fresh", true]);
    await evaluate(admin, `(async () => {
      document.querySelector('input[name="launch_mode"][value="resume"]').click();
      await Promise.resolve();
    })()`);
    assert.equal(await evaluate(admin, 'document.querySelector("#starting").value'), "latest");
    assert.deepEqual(await evaluate(admin, '[...document.querySelector("#starting").options].map(option => option.value)'),
      ["latest", third.training.model_revision, second.training.model_revision, first.training.model_revision]);

    await evaluate(admin, `(() => {
      document.querySelector("#starting").value = ${JSON.stringify(first.training.model_revision)};
      document.querySelector("#starting").dispatchEvent(new Event("change", { bubbles: true }));
      document.querySelector("#rounds").value = 1;
      document.querySelector("#runs").value = 1;
      document.querySelector("#seed").value = 105;
      document.querySelector("input[name=character][value=watcher]").click();
      document.querySelector("#experiment").requestSubmit();
    })()`);
    const continuation = await waitFor(async () => {
      const [state] = await reports(devtools, [admin]);
      return state.experiments.find(({ manifest }) => manifest.series_id !== first.manifest.series_id)?.manifest;
    }, "launch from a selected dual-brain revision");
    await verifyAdminMessage(otpControlVm, continuation, authority);
    assert.equal(continuation.character, "watcher");
    assert.equal(continuation.launch_mode, "resume");
    assert.equal(continuation.optimizer_state, "restored");
    assert.equal(continuation.parent_model_revision, first.training.model_revision);
    assert.equal(continuation.model_revision, first.training.model_revision);
    assert.equal(Object.hasOwn(continuation, "init_seed"), false);
    await waitFor(() => evaluate(admin, 'document.querySelector("dialog[open]") === null'),
      "the continuation closes the experiment dialog");

    const { playback, audit, greedy, strategicStep, tacticalStep, highPlayback, highAudit, highSummary } =
      await checkWideCampaign(evaluate, inspector);
    assert.equal(highSummary.truncated, 0);
    assert(highSummary.combats > 0);
    assert(highSummary.decisions > 8);
    assert.equal(highAudit.verification, "experience_record");
    assert.deepEqual(highPlayback, { ...highAudit, verification: "recorded_actions" });
    assert.equal(playback.verification, "recorded_actions");
    assert.equal(audit.verification, "experience_record");
    assert.deepEqual(playback, { ...audit, verification: "recorded_actions" });
    assert(greedy);
    assert(strategicStep > 0 && tacticalStep > 0);

    await evaluate(admin, `(() => {
      const form = [...document.querySelectorAll("[data-experiment-series] [data-extend-series]")]
        .find((form) => form.dataset.extendSeries === ${JSON.stringify(second.manifest.series_id)});
      if (form.elements.extraRounds.max !== "197") throw new Error("Wrong Add Rounds limit");
      form.elements.extraRounds.value = "197";
      form.requestSubmit();
    })()`);
    const fourthId = `${second.manifest.series_id}:4`;
    const extended = await waitFor(async () => {
      const [state] = await reports(devtools, [admin]);
      return state.experiments.find(({ manifest }) => manifest.id === fourthId)?.manifest;
    }, "Add Rounds signs an extension through Round 200");
    assert.equal(extended.rounds, 200);

    return {
      browser: browser.product, peers: 2, runsPerRound: runs, simulations: 4, rounds: roundReports, trends,
      highSimulationCampaign: { seed: 1_000_007, simulations: 16, combats: highSummary.combats, decisions: highSummary.decisions },
      extendedToRound: extended.rounds,
      learnMs: Math.round(learnMs), totalMs: Math.round(performance.now() - launchTime), verifiedReplay: seed, pairedReplay, playbackMs: { cold: Math.round(cold.elapsed), warm: Math.round(warm.elapsed), reopened: Math.round(reopened.elapsed), reopenedWorker: Math.round(reopened.workerMs) }, continuationStep: [first.training.strategic_optimizer_steps, first.training.optimizer_steps],
    };
  } finally {
    await devtools.call("Target.disposeBrowserContext", { browserContextId });
  }
}

const assets = await loadSwarmAssets(options["skip-build"]);
assets.set("/test-local-store.mjs", {
  raw: await readFile(new URL("./local_store.mjs", import.meta.url)), type: "text/javascript",
});
const blocked = [];
const service = await serve(assets, {
  attach: attachRelay,
  handleRequest(request, response) {
    if (!/^\/(?:blobs|rooms|models)\//.test(request.url) && !/\.bin(?:\?|$)/.test(request.url)) return false;
    blocked.push([request.method, request.url]);
    response.writeHead(404).end();
    return true;
  },
});
try {
  const report = await withChrome(options.chrome, (devtools, browser) => verify(devtools, browser, service.origin));
  assert.deepEqual(blocked, []);
  console.log(JSON.stringify({ ...report, storageRequests: 0, staticModelRequests: 0 }, null, 2));
} finally {
  for (const socket of service.relay.clients) socket.terminate();
  service.relay.close();
  service.server.closeAllConnections();
  service.server.close();
}
