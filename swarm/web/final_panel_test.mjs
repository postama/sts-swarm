import assert from "node:assert/strict";
import { readFile } from "node:fs/promises";
import { parseArgs } from "node:util";
import { attachRelay } from "../signaling/local.mjs";
import { pairedEvaluationReport, pairedReportMarkdown } from "../ui/src/evaluation_pairs.js";
import { finalEvalId, pinAuthority, verifyAdmin } from "./protocol.mjs";
import { reports, waitFor, withChrome } from "./chrome.mjs";
import { loadSwarmAssets, serve } from "./hosting.mjs";

const { values: options } = parseArgs({
  options: {
    headless: { type: "boolean" },
    "skip-build": { type: "boolean" },
    chrome: { type: "string" },
  },
});
if (!options.headless) throw new Error("Run with --headless");

const room = "final-panel-e2e";

function trackIndexedDbWrites() {
  window.finalPanelWriteLog = [];
  const origPut = IDBObjectStore.prototype.put;
  IDBObjectStore.prototype.put = function (value, ...rest) {
    if (this.name === "final_panels") {
      try {
        const parsed = JSON.parse(new TextDecoder().decode(value.bytes));
        window.finalPanelWriteLog.push({
          store: "final_panels",
          seriesId: parsed.series_id,
          frozen: Boolean(parsed.comparison),
          baseline: parsed.comparison?.baseline?.model_revision ?? null,
          candidate: parsed.comparison?.candidate?.model_revision ?? null,
        });
      } catch {
        // ignore
      }
    } else if (this.name === "tier1") {
      try {
        const parsed = JSON.parse(new TextDecoder().decode(value.bytes));
        if (parsed.type === "manifest" && parsed.eval_panel === "final") {
          window.finalPanelWriteLog.push({
            store: "tier1",
            manifestId: parsed.id,
            evalRole: parsed.eval_role,
            modelRevision: parsed.model_revision,
          });
        }
      } catch {
        // ignore
      }
    }
    return origPut.call(this, value, ...rest);
  };
}

async function captureJsonExport(evaluate, tab, selector) {
  return JSON.parse(await evaluate(tab, `(async () => {
    const original = URL.createObjectURL;
    const click = HTMLAnchorElement.prototype.click;
    try {
      HTMLAnchorElement.prototype.click = () => {};
      const captured = new Promise((resolve) => {
        URL.createObjectURL = (blob) => { resolve(blob.text()); return original(blob); };
      });
      document.querySelector(${JSON.stringify(selector)}).click();
      return await captured;
    } finally {
      URL.createObjectURL = original;
      HTMLAnchorElement.prototype.click = click;
    }
  })()`));
}

async function verify(devtools, browser, origin) {
  const init = `(${trackIndexedDbWrites.toString()})()`;
  const admin = await devtools.open(`${origin}/?room=${room}&workers=2`, undefined, { init });
  const evaluate = (tab, expression) => devtools.evaluate(tab.sessionId, expression);
  const setInput = (selector, value) => evaluate(admin, `(() => {
    const el = document.querySelector(${JSON.stringify(selector)});
    el.value = ${JSON.stringify(String(value))};
    el.dispatchEvent(new Event("input", { bubbles: true }));
    el.dispatchEvent(new Event("change", { bubbles: true }));
  })()`);

  // Start local compute workers through the normal UI.
  await evaluate(admin, 'document.querySelector("#show-swarm").click()');
  await waitFor(async () => {
    const [status] = await reports(devtools, [admin]);
    return status.joined && status.canSign;
  }, "admin joins room");
  await evaluate(admin, 'document.querySelector("#start-contributing").click()');
  await waitFor(async () => {
    const [status] = await reports(devtools, [admin]);
    return status.workers === 2;
  }, "local compute workers start");

  // Launch a small 2-round seeded series on the development panel.
  await evaluate(admin, 'document.querySelector("#show-experiments").click()');
  await evaluate(admin, 'document.querySelector("#new-experiment").click()');
  await evaluate(admin, `(() => {
    const set = (id, val) => {
      const el = document.querySelector(id);
      el.value = String(val);
      el.dispatchEvent(new Event("input", { bubbles: true }));
      el.dispatchEvent(new Event("change", { bubbles: true }));
    };
    set("#rounds", 2);
    set("#runs", 2);
    set("#simulations", 1);
    set("#eval-runs", 2);
    set("#eval-start-seed", 1000000);
    set("#seed", 101);
    set("#init-seed", 77);
    document.querySelector("#experiment").requestSubmit();
  })()`);

  const trainedState = await waitFor(async () => {
    const [status] = await reports(devtools, [admin]);
    for (const run of status.experiments) {
      if (run.trainingError) throw new Error(run.trainingError);
    }
    const trainRuns = status.experiments.filter(({ manifest }) => manifest.phase === "train");
    const devEvals = status.experiments.filter(({ manifest }) => manifest.phase === "eval" && !manifest.eval_panel);
    if (trainRuns.length !== 2 || devEvals.length !== 2) return false;
    if (!trainRuns.every((r) => r.results.length === 2 && r.training)) return false;
    if (!devEvals.every((r) => r.results.length === 2)) return false;
    return status;
  }, "two training rounds and two development evaluations complete", 180_000);

  const trainRuns = trainedState.experiments
    .filter(({ manifest }) => manifest.phase === "train")
    .sort((a, b) => a.manifest.round - b.manifest.round);
  const seriesId = trainRuns[0].manifest.series_id;
  const baselineRev = trainRuns[0].training.model_revision;
  const candidateRev = trainRuns[1].training.model_revision;
  const authority = await pinAuthority(room, trainedState.publicKey);

  // Open Final panel modal and verify overlapping seed range is rejected.
  await evaluate(admin, `document.querySelector('[data-final-panel=${JSON.stringify(seriesId)}]').click()`);
  await waitFor(() => evaluate(admin, '!!document.querySelector("#final-panel-modal[open]")'), "final panel modal opens");

  await setInput("#final-start-seed", 1000001);
  await setInput("#final-eval-runs", 4);
  assert.equal(await evaluate(admin, 'document.querySelector("[data-final-coverage]")?.dataset.finalCoverage'), "overlap");
  assert.equal(await evaluate(admin, 'document.querySelector("#reserve-final-panel").disabled'), true);

  // Reserve a disjoint final panel on seeds 105..108 (right after training 101..104, disjoint from dev 1000000..1000001).
  await setInput("#final-start-seed", 105);
  await setInput("#final-eval-runs", 4);
  await setInput("#final-simulations", 1);
  assert.equal(await evaluate(admin, 'document.querySelector("[data-final-coverage]")?.dataset.finalCoverage'), "disjoint");
  await evaluate(admin, 'document.querySelector("#reserve-final-panel").click()');

  await waitFor(async () => {
    const [status] = await reports(devtools, [admin]);
    return Boolean(status.finalPanels?.[seriesId]?.panel);
  }, "final panel reservation persists");

  // Verify reservation is persisted in IndexedDB before use (with comparison: null).
  const persistedReservation = await evaluate(admin, `(async () => {
    const { LocalStore } = await import("/test-local-store.mjs");
    const status = swarmStatus();
    const store = new LocalStore({ room: status.room, publicHex: status.publicKey, engineVersion: status.engineVersion });
    const records = await store.loadFinalPanels();
    return records.find((r) => r.series_id === ${JSON.stringify(seriesId)}) ?? null;
  })()`);
  assert.equal(persistedReservation.panel.start_seed, 105);
  assert.equal(persistedReservation.panel.eval_runs, 4);
  assert.equal(persistedReservation.comparison, null);

  // Close modal and verify extending the series by 1 round (seeds 105..106) is rejected.
  await evaluate(admin, 'document.querySelector("#final-panel-modal header button").click()');
  await waitFor(() => evaluate(admin, 'document.querySelector("#final-panel-modal[open]") === null'), "final panel modal closes");

  await evaluate(admin, `(() => {
    const form = document.querySelector('[data-extend-series=${JSON.stringify(seriesId)}]');
    form.elements.extraRounds.value = "1";
    form.requestSubmit();
  })()`);
  await waitFor(
    () => evaluate(admin, 'document.querySelector(".notebook-actions [role=alert]")?.textContent.includes("reserved final panel (105–108)")'),
    "series extension consuming reserved seeds is rejected",
  );

  // Re-open modal, select baseline (R1) and candidate (R2), freeze and schedule final comparison.
  await evaluate(admin, `document.querySelector('[data-final-panel=${JSON.stringify(seriesId)}]').click()`);
  await waitFor(() => evaluate(admin, '!!document.querySelector("#start-final-comparison")'), "freeze form visible");
  await setInput("#final-baseline", baselineRev);
  await setInput("#final-candidate", candidateRev);
  assert.equal(await evaluate(admin, 'document.querySelector("[data-final-coverage]")?.dataset.finalCoverage'), "disjoint");
  await evaluate(admin, 'document.querySelector("#start-final-comparison").click()');

  const finalState = await waitFor(async () => {
    const [status] = await reports(devtools, [admin]);
    const base = status.experiments.find(({ manifest }) => manifest.id === finalEvalId(seriesId, "baseline"));
    const cand = status.experiments.find(({ manifest }) => manifest.id === finalEvalId(seriesId, "candidate"));
    if (!base || !cand) return false;
    if (base.results.length !== 4 || cand.results.length !== 4) return false;
    return { status, base, cand };
  }, "both final panel evaluations complete", 180_000);

  // Verify both exact checkpoint revisions were persisted in final_panels BEFORE either final manifest was written to tier1.
  const writeLog = await evaluate(admin, "window.finalPanelWriteLog");
  const freezeIndex = writeLog.findIndex((entry) =>
    entry.store === "final_panels" && entry.frozen && entry.baseline === baselineRev && entry.candidate === candidateRev);
  const firstManifestIndex = writeLog.findIndex((entry) => entry.store === "tier1");
  assert.ok(freezeIndex >= 0, "frozen checkpoint revisions persisted to final_panels");
  assert.ok(firstManifestIndex > freezeIndex, "both frozen revisions persisted before either final manifest was scheduled");

  // Verify both final manifests have identical settings and valid signatures.
  const { base, cand } = finalState;
  await verifyAdmin(base.manifest, authority);
  await verifyAdmin(cand.manifest, authority);
  assert.equal(base.manifest.model_revision, baselineRev);
  assert.equal(cand.manifest.model_revision, candidateRev);
  assert.equal(base.manifest.eval_panel, "final");
  assert.equal(cand.manifest.eval_panel, "final");
  assert.equal(base.manifest.eval_role, "baseline");
  assert.equal(cand.manifest.eval_role, "candidate");
  for (const key of [
    "series_id", "phase", "eval_panel", "start_seed", "eval_start_seed", "eval_runs", "chunk_count",
    "simulations", "character", "ascension", "width", "layers", "heads", "engine_version",
  ]) {
    assert.equal(base.manifest[key], cand.manifest[key], `final manifests match on ${key}`);
  }

  // Open final report view and export JSON before reload.
  await waitFor(() => evaluate(admin, '!!document.querySelector("#open-final-report")'), "final report ready in modal");
  await evaluate(admin, 'document.querySelector("#open-final-report").click()');
  await waitFor(() => evaluate(admin, '!!document.querySelector("#paired-evaluation[open]")'), "paired final report opens");
  assert.equal(await evaluate(admin, 'document.querySelector("[data-paired-panel]")?.dataset.pairedPanel'), "final");
  assert.equal(await evaluate(admin, 'document.querySelector("[data-paired-ancestry]")?.dataset.pairedAncestry'), "disjoint");
  assert.equal(await evaluate(admin, 'document.querySelectorAll("#paired-evaluation .rounds select").length'), 0);

  const initialExport = await captureJsonExport(evaluate, admin, "#export-paired-report");
  const expectedReport = pairedEvaluationReport(base, cand, {
    finalPanel: finalState.status.finalPanels[seriesId],
  });
  assert.deepEqual(initialExport, expectedReport);
  assert.equal(initialExport.panel, "final");
  assert.equal(initialExport.checkpoints.baseline.model_revision, baselineRev);
  assert.equal(initialExport.checkpoints.candidate.model_revision, candidateRev);
  assert.equal(initialExport.ancestry.status, "disjoint");

  // Reload the browser tab and verify preservation, exact report reproduction, and immutability.
  await devtools.call("Page.reload", {}, admin.sessionId);
  await waitFor(
    () => evaluate(admin, 'typeof window.swarmStatus === "function"').catch(() => false),
    "reloaded page mounts swarm app",
  );
  await waitFor(async () => {
    const [status] = await reports(devtools, [admin]);
    return status?.joined &&
      Boolean(status.finalPanels?.[seriesId]?.comparison) &&
      status.experiments.some(({ manifest }) => manifest.id === finalEvalId(seriesId, "baseline")) &&
      status.experiments.some(({ manifest }) => manifest.id === finalEvalId(seriesId, "candidate"));
  }, "reload restores frozen final comparison and results");

  // Open Final panel modal after reload: verify no reservation or checkpoint selection controls exist (cannot overwrite).
  await evaluate(admin, `document.querySelector('[data-final-panel=${JSON.stringify(seriesId)}]').click()`);
  await waitFor(() => evaluate(admin, '!!document.querySelector("#final-panel-modal[open]")'), "final modal opens after reload");
  assert.equal(await evaluate(admin, 'document.querySelector("#reserve-final-panel")'), null);
  assert.equal(await evaluate(admin, 'document.querySelector("#start-final-comparison")'), null);
  assert.equal(await evaluate(admin, 'document.querySelector("#final-baseline")'), null);
  assert.equal(await evaluate(admin, 'document.querySelector("#final-candidate")'), null);
  assert.equal(await evaluate(admin, 'document.querySelector("[data-frozen-baseline]")?.dataset.frozenBaseline'), baselineRev);
  assert.equal(await evaluate(admin, 'document.querySelector("[data-frozen-candidate]")?.dataset.frozenCandidate'), candidateRev);

  // Reproduce the final report after reload and assert bit-for-bit equality.
  const reloadedExport = await captureJsonExport(evaluate, admin, "#export-final-report");
  assert.deepEqual(reloadedExport, initialExport);

  // Verify routine development evaluations remain separate and intact.
  const reloadedStatus = (await reports(devtools, [admin]))[0];
  const devEvalsAfterReload = reloadedStatus.experiments.filter(({ manifest }) => manifest.phase === "eval" && !manifest.eval_panel);
  assert.equal(devEvalsAfterReload.length, 2);
  assert.ok(devEvalsAfterReload.every(({ manifest }) => manifest.eval_start_seed === 1_000_000));

  return {
    browser: browser.product,
    seriesId,
    writeOrderVerified: { freezeIndex, firstManifestIndex },
    reloadedExactMatch: true,
    sampleFinalReport: reloadedExport,
    sampleFinalMarkdown: pairedReportMarkdown(reloadedExport),
  };
}

const assets = await loadSwarmAssets(options["skip-build"]);
assets.set("/test-local-store.mjs", {
  raw: await readFile(new URL("./local_store.mjs", import.meta.url)),
  type: "text/javascript",
});
const service = await serve(assets, { attach: attachRelay });
try {
  const result = await withChrome(options.chrome, (devtools, browser) => verify(devtools, browser, service.origin));
  console.log(JSON.stringify(result, null, 2));
} finally {
  for (const socket of service.relay.clients) socket.terminate();
  service.relay.close();
  service.server.closeAllConnections();
  service.server.close();
}
