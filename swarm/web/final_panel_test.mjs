import { otpControlVm } from "./otp_bridge.mjs";
import assert from "node:assert/strict";
import { readFile } from "node:fs/promises";
import { parseArgs } from "node:util";
import { attachRelay } from "../signaling/local.mjs";
import { pairedEvaluationReport, pairedReportMarkdown } from "../ui/src/evaluation_pairs.js";
import { pinAuthority } from "./protocol.mjs";
import { verifyAdminMessage } from "./test/admin.mjs";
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
  const clickWhenReady = (tab, selector, label) => waitFor(() => evaluate(tab, `(() => {
    const button = document.querySelector(${JSON.stringify(selector)});
    if (!button || button.disabled) return false;
    button.click();
    return true;
  })()`), label);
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
  await waitFor(() => evaluate(admin, `(() => {
    const button = document.querySelector("#new-experiment:enabled");
    if (!button) return false;
    button.click();
    return true;
  })()`), "the new experiment button is ready");
  await waitFor(() => evaluate(admin, '!!document.querySelector("dialog.launch-dialog[open] #experiment")'), "launch dialog opens");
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
  const baselineId = await otpControlVm.controlCall(["format_id", "final_eval", seriesId, "baseline"]);
  const candidateId = await otpControlVm.controlCall(["format_id", "final_eval", seriesId, "candidate"]);
  const baselineRev = trainRuns[0].training.model_revision;
  const candidateRev = trainRuns[1].training.model_revision;
  const authority = await pinAuthority(room, trainedState.publicKey);

  // Open Final panel modal and verify overlapping seed range is rejected.
  await clickWhenReady(admin, `[data-final-panel=${JSON.stringify(seriesId)}]`, "final panel button is ready");
  await waitFor(() => evaluate(admin, '!!document.querySelector("#final-panel-modal[open]")'), "final panel modal opens");

  await setInput("#final-start-seed", 1000001);
  await setInput("#final-eval-runs", 4);
  await waitFor(() => evaluate(admin, 'document.querySelector("[data-final-coverage]")?.dataset.finalCoverage === "overlap"'), "OTP reports final panel seed overlap");
  assert.equal(await evaluate(admin, 'document.querySelector("#reserve-final-panel").disabled'), true);

  // Reserve a disjoint final panel on seeds 105..108 (right after training 101..104, disjoint from dev 1000000..1000001).
  await setInput("#final-start-seed", 105);
  await setInput("#final-eval-runs", 4);
  await setInput("#final-simulations", 1);
  await waitFor(() => evaluate(admin, 'document.querySelector("[data-final-coverage]")?.dataset.finalCoverage === "disjoint"'), "OTP reports disjoint final panel seeds");
  await clickWhenReady(admin, "#reserve-final-panel", "reservation form is ready");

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
  await clickWhenReady(admin, `[data-final-panel=${JSON.stringify(seriesId)}]`, "final panel button is ready");
  await waitFor(() => evaluate(admin, '!!document.querySelector("#start-final-comparison")'), "freeze form visible");
  await setInput("#final-baseline", baselineRev);
  await setInput("#final-candidate", candidateRev);
  await waitFor(() => evaluate(admin, 'document.querySelector("[data-final-coverage]")?.dataset.finalCoverage === "disjoint"'), "OTP reports compatible comparison coverage");
  await clickWhenReady(admin, "#start-final-comparison", "comparison form is ready");

  const finalState = await waitFor(async () => {
    const [status] = await reports(devtools, [admin]);
    const base = status.experiments.find(({ manifest }) => manifest.id === baselineId);
    const cand = status.experiments.find(({ manifest }) => manifest.id === candidateId);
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
  await verifyAdminMessage(otpControlVm, base.manifest, authority);
  await verifyAdminMessage(otpControlVm, cand.manifest, authority);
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
      status.experiments.some(({ manifest }) => manifest.id === baselineId) &&
      status.experiments.some(({ manifest }) => manifest.id === candidateId);
  }, "reload restores frozen final comparison and results");

  // Open Final panel modal after reload: verify no reservation or checkpoint selection controls exist (cannot overwrite).
  await clickWhenReady(admin, `[data-final-panel=${JSON.stringify(seriesId)}]`, "final panel button is ready");
  await waitFor(() => evaluate(admin, '!!document.querySelector("#final-panel-modal[open]")'), "final modal opens after reload");
  assert.equal(await evaluate(admin, 'document.querySelector("#reserve-final-panel")'), null);
  assert.equal(await evaluate(admin, 'document.querySelector("#start-final-comparison")'), null);
  assert.equal(await evaluate(admin, 'document.querySelector("#final-baseline")'), null);
  assert.equal(await evaluate(admin, 'document.querySelector("#final-candidate")'), null);
  assert.equal(await evaluate(admin, 'document.querySelector("[data-frozen-baseline]")?.dataset.frozenBaseline'), baselineRev);
  assert.equal(await evaluate(admin, 'document.querySelector("[data-frozen-candidate]")?.dataset.frozenCandidate'), candidateRev);

  // Reproduce the final report after reload and assert bit-for-bit equality.
  await waitFor(() => evaluate(admin, '!!document.querySelector("#export-final-report")'), "reloaded final report is ready");
  const reloadedExport = await captureJsonExport(evaluate, admin, "#export-final-report");
  assert.deepEqual(reloadedExport, initialExport);

  // Verify routine development evaluations remain separate and intact.
  const reloadedStatus = (await reports(devtools, [admin]))[0];
  const devEvalsAfterReload = reloadedStatus.experiments.filter(({ manifest }) => manifest.phase === "eval" && !manifest.eval_panel);
  assert.equal(devEvalsAfterReload.length, 2);
  assert.ok(devEvalsAfterReload.every(({ manifest }) => manifest.eval_start_seed === 1_000_000));

  // --- Interrupted publication recovery (reload after freeze only, and after baseline only) ---
  const deleteTier1Manifest = async (tab, manifestId) => {
    const deleted = await evaluate(tab, `(async () => {
      const status = swarmStatus();
      const db = await new Promise((resolve, reject) => {
        const req = indexedDB.open("spire-swarm");
        req.onerror = () => reject(req.error);
        req.onsuccess = () => resolve(req.result);
      });
      const tx = db.transaction("tier1", "readwrite");
      const store = tx.objectStore("tier1");
      const scope = [status.room, status.publicKey, status.engineVersion];
      let removed = 0;
      await new Promise((resolve, reject) => {
        const cursorReq = store.index("scope").openKeyCursor(scope);
        cursorReq.onerror = () => reject(cursorReq.error);
        cursorReq.onsuccess = () => {
          const cursor = cursorReq.result;
          if (!cursor) return;
          const primaryKey = cursor.primaryKey;
          if (Array.isArray(primaryKey) && primaryKey[4] === ${JSON.stringify(manifestId)}) {
            store.delete(primaryKey);
            removed++;
          }
          cursor.continue();
        };
        tx.oncomplete = resolve;
        tx.onabort = () => reject(tx.error);
      });
      db.close();
      return removed;
    })()`);
    assert.ok(deleted > 0, `expected to delete tier1 records for ${manifestId}, deleted ${deleted}`);
  };

  // Case A: Reload immediately after freeze is persisted (neither final manifest in tier1).
  await deleteTier1Manifest(admin, baselineId);
  await deleteTier1Manifest(admin, candidateId);
  await devtools.call("Page.reload", {}, admin.sessionId);
  await waitFor(
    () => evaluate(admin, 'typeof window.swarmStatus === "function"').catch(() => false),
    "reloaded page mounts for freeze-only recovery",
  );
  const recoveredFromFreezeOnly = await waitFor(async () => {
    const [status] = await reports(devtools, [admin]);
    const bases = status.experiments.filter(({ manifest }) => manifest.id === baselineId);
    const cands = status.experiments.filter(({ manifest }) => manifest.id === candidateId);
    if (bases.length !== 1 || cands.length !== 1) return false;
    return { base: bases[0].manifest, cand: cands[0].manifest };
  }, "reload after freeze-only publishes both final manifests");
  assert.equal(recoveredFromFreezeOnly.base.model_revision, baselineRev);
  assert.equal(recoveredFromFreezeOnly.cand.model_revision, candidateRev);
  assert.equal(recoveredFromFreezeOnly.base.eval_start_seed, 105);
  assert.equal(recoveredFromFreezeOnly.cand.eval_start_seed, 105);

  // Case B: Reload after only baseline is published (candidate missing from tier1).
  const baselineCreatedBefore = recoveredFromFreezeOnly.base.created_at;
  await deleteTier1Manifest(admin, candidateId);
  await devtools.call("Page.reload", {}, admin.sessionId);
  await waitFor(
    () => evaluate(admin, 'typeof window.swarmStatus === "function"').catch(() => false),
    "reloaded page mounts for baseline-only recovery",
  );
  const recoveredFromBaselineOnly = await waitFor(async () => {
    const [status] = await reports(devtools, [admin]);
    const bases = status.experiments.filter(({ manifest }) => manifest.id === baselineId);
    const cands = status.experiments.filter(({ manifest }) => manifest.id === candidateId);
    if (bases.length !== 1 || cands.length !== 1) return false;
    return { base: bases[0].manifest, cand: cands[0].manifest };
  }, "reload after baseline-only publishes missing candidate manifest");
  assert.equal(recoveredFromBaselineOnly.base.created_at, baselineCreatedBefore);
  assert.equal(recoveredFromBaselineOnly.base.model_revision, baselineRev);
  assert.equal(recoveredFromBaselineOnly.cand.model_revision, candidateRev);
  assert.equal(recoveredFromBaselineOnly.base.eval_start_seed, recoveredFromBaselineOnly.cand.eval_start_seed);
  assert.equal(recoveredFromBaselineOnly.base.eval_runs, recoveredFromBaselineOnly.cand.eval_runs);

  // --- Concurrent admin tab freeze race + stale reservation edit ---
  // Reset final_panels and final manifests for this series to an unfrozen reservation, then race two admin tabs.
  const initialFreshRev = trainRuns[0].manifest.model_revision;
  await deleteTier1Manifest(admin, baselineId);
  await deleteTier1Manifest(admin, candidateId);
  await evaluate(admin, `(async () => {
    const status = swarmStatus();
    const db = await new Promise((resolve, reject) => {
      const req = indexedDB.open("spire-swarm");
      req.onerror = () => reject(req.error);
      req.onsuccess = () => resolve(req.result);
    });
    const tx = db.transaction("final_panels", "readwrite");
    const store = tx.objectStore("final_panels");
    const key = [status.room, status.publicKey, status.engineVersion, ${JSON.stringify(seriesId)}];
    store.delete(key);
    await new Promise((resolve, reject) => {
      tx.oncomplete = resolve;
      tx.onabort = () => reject(tx.error);
    });
    db.close();
  })()`);

  // Reload tab A and open a second admin tab B in the same browser context (sharing IndexedDB).
  const adminUrl = await evaluate(admin, "location.href");
  await devtools.call("Page.reload", {}, admin.sessionId);
  await waitFor(
    () => evaluate(admin, 'typeof window.swarmStatus === "function"').catch(() => false),
    "tab A reloads for concurrent freeze race",
  );
  await waitFor(async () => (await reports(devtools, [admin]))[0]?.joined, "tab A joins room");

  // Reserve an unfrozen final panel in tab A.
  await clickWhenReady(admin, `[data-final-panel=${JSON.stringify(seriesId)}]`, "final panel button is ready");
  await waitFor(() => evaluate(admin, '!!document.querySelector("#reserve-final-panel")'), "tab A reserve form opens");
  await setInput("#final-start-seed", 300);
  await setInput("#final-eval-runs", 2);
  await setInput("#final-simulations", 1);
  await clickWhenReady(admin, "#reserve-final-panel", "reservation form is ready");
  await waitFor(async () => Boolean((await reports(devtools, [admin]))[0]?.finalPanels?.[seriesId]?.panel), "tab A reserves panel");

  const tabB = await devtools.open(adminUrl);
  await waitFor(
    () => evaluate(tabB, 'typeof window.swarmStatus === "function"').catch(() => false),
    "tab B mounts swarm app",
  );
  await waitFor(
    async () => Boolean((await reports(devtools, [tabB]))[0]?.finalPanels?.[seriesId]?.panel),
    "tab B loads shared unfrozen reservation",
  );

  // Open freeze form in tab B with a DIFFERENT checkpoint pair (initialFreshRev vs candidateRev)
  // while tab A has (baselineRev vs candidateRev). Wait for tab B's button and both tabs' options to render.
  const panelButtonSelector = `[data-final-panel=${JSON.stringify(seriesId)}]`;
  await waitFor(
    () => evaluate(tabB, `Boolean(document.querySelector(${JSON.stringify(panelButtonSelector)}))`),
    "tab B final panel button renders",
  );
  await evaluate(tabB, `document.querySelector(${JSON.stringify(panelButtonSelector)}).click()`);
  await waitFor(() => evaluate(tabB, '!!document.querySelector("#start-final-comparison")'), "tab B freeze form opens");

  const hasOptions = (tab, baselineOption, candidateOption) => evaluate(tab, `(() => {
    const b = document.querySelector("#final-baseline");
    const c = document.querySelector("#final-candidate");
    if (!b || !c) return false;
    const bHas = [...b.options].some((o) => o.value === ${JSON.stringify(baselineOption)});
    const cHas = [...c.options].some((o) => o.value === ${JSON.stringify(candidateOption)});
    return bHas && cHas;
  })()`);
  await waitFor(() => hasOptions(admin, baselineRev, candidateRev), "tab A checkpoint options render");
  await waitFor(() => hasOptions(tabB, initialFreshRev, candidateRev), "tab B checkpoint options render");

  await evaluate(admin, `(() => {
    const b = document.querySelector("#final-baseline");
    const c = document.querySelector("#final-candidate");
    b.value = ${JSON.stringify(baselineRev)};
    b.dispatchEvent(new Event("change", { bubbles: true }));
    c.value = ${JSON.stringify(candidateRev)};
    c.dispatchEvent(new Event("change", { bubbles: true }));
  })()`);
  await evaluate(tabB, `(() => {
    const b = document.querySelector("#final-baseline");
    const c = document.querySelector("#final-candidate");
    b.value = ${JSON.stringify(initialFreshRev)};
    b.dispatchEvent(new Event("change", { bubbles: true }));
    c.value = ${JSON.stringify(candidateRev)};
    c.dispatchEvent(new Event("change", { bubbles: true }));
  })()`);

  await Promise.all([admin, tabB].map((tab) =>
    waitFor(() => evaluate(tab, '!!document.querySelector("#start-final-comparison:enabled")'), "OTP validates the selected checkpoints"),
  ));
  // Trigger both freezes concurrently!
  await Promise.all([
    evaluate(admin, 'document.querySelector("#start-final-comparison").click()'),
    evaluate(tabB, 'document.querySelector("#start-final-comparison").click()'),
  ]);

  // Wait for both tabs to settle: one wins, the other surfaces the existing-freeze error and adopts the winner.
  const raceResult = await waitFor(async () => {
    const [statA, statB] = await reports(devtools, [admin, tabB]);
    const errA = await evaluate(admin, 'document.querySelector("#final-panel-error")?.textContent ?? ""');
    const errB = await evaluate(tabB, 'document.querySelector("#final-panel-error")?.textContent ?? ""');
    const frozenA = statA.finalPanels?.[seriesId]?.comparison;
    const frozenB = statB.finalPanels?.[seriesId]?.comparison;
    if (!frozenA || !frozenB) return false;
    if (!errA && !errB) return false;
    return { statA, statB, errA, errB, frozenA, frozenB };
  }, "concurrent freeze race resolves with one winner and one conflict report");

  assert.equal(Number(Boolean(raceResult.errA)) + Number(Boolean(raceResult.errB)), 1);
  assert.match(raceResult.errA || raceResult.errB, /already recorded for this series/);
  assert.equal(raceResult.frozenA.baseline.model_revision, raceResult.frozenB.baseline.model_revision);
  assert.equal(raceResult.frozenA.candidate.model_revision, raceResult.frozenB.candidate.model_revision);

  // Verify IndexedDB holds the single winning freeze and a stale reservation edit cannot overwrite it.
  const staleCheck = await evaluate(tabB, `(async () => {
    const { LocalStore } = await import("/test-local-store.mjs");
    const status = swarmStatus();
    const store = new LocalStore({ room: status.room, publicHex: status.publicKey, engineVersion: status.engineVersion });
    const stale = await store.putFinalPanel({
      version: 1,
      series_id: ${JSON.stringify(seriesId)},
      panel: { start_seed: 999, eval_runs: 2, simulations: 1, character: "all", ascension: 0 },
      reserved_at: Date.now(),
      comparison: null,
    });
    return stale;
  })()`);
  assert.equal(staleCheck.written, false);
  assert.equal(staleCheck.record.comparison.baseline.model_revision, raceResult.frozenA.baseline.model_revision);
  assert.equal(staleCheck.record.panel.start_seed, 300);

  return {
    browser: browser.product,
    seriesId,
    writeOrderVerified: { freezeIndex, firstManifestIndex },
    reloadedExactMatch: true,
    interruptedRecoveryVerified: {
      freezeOnlyRecovered: true,
      baselineOnlyRecovered: true,
    },
    concurrentRaceVerified: {
      winningBaseline: raceResult.frozenA.baseline.model_revision.slice(0, 8),
      conflictMessage: raceResult.errA || raceResult.errB,
      staleReservationRejected: !staleCheck.written,
    },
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
