import assert from "node:assert/strict";
import { execFileSync } from "node:child_process";
import { readFile, writeFile } from "node:fs/promises";
import { arch, cpus, platform, totalmem } from "node:os";
import { setTimeout as delay } from "node:timers/promises";
import { parseArgs } from "node:util";
import { attachRelay } from "../signaling/local.mjs";
import { reports, waitFor, withChrome } from "./chrome.mjs";
import { loadSwarmAssets, serve } from "./hosting.mjs";

const { values } = parseArgs({
  options: {
    "duration-min": { type: "string", default: "60" },
    "sample-sec": { type: "string", default: "30" },
    runs: { type: "string", default: "64" },
    rounds: { type: "string", default: "6" },
    simulations: { type: "string", default: "4" },
    "eval-runs": { type: "string", default: "8" },
    "skip-build": { type: "boolean" },
    chrome: { type: "string" },
    output: { type: "string", default: "/tmp/m8-endurance.json" },
  },
});

const durationMin = Number(values["duration-min"]);
const sampleSec = Number(values["sample-sec"]);
const runsPerRound = Number(values.runs);
const roundsPerSeries = Number(values.rounds);
const simulations = Number(values.simulations);
const evalRuns = Number(values["eval-runs"]);
const outputPath = values.output;

assert(durationMin >= 1);
assert(sampleSec >= 5);

function instrumentAssets(files) {
  const workers = [...files].filter(([path]) => path === "/out/worker.mjs" || path.endsWith("/out/worker.mjs"));
  assert(workers.length > 0, "Missing Popcorn worker in swarm assets");
  for (const [path, workerAsset] of workers) {
    let src = workerAsset.raw.toString("utf8");
    src = src.replace(
      "moduleConfig.wasmMemory = new WebAssembly.Memory({",
      "self.__spireMaxMemoryBytes = opts.maxMemoryBytes; moduleConfig.wasmMemory = self.__spireWasmMemory = new WebAssembly.Memory({",
    );
    src = src.replace(
      "async function dispatch(event) {",
      `async function dispatch(event) {
    if (event?.data?.type === "__spire_mem_probe") {
      self.postMessage({
        type: "__spire_mem_probe_reply",
        id: event.data.id,
        linearBytes: self.__spireWasmMemory?.buffer?.byteLength ?? null,
        maxBytes: self.__spireMaxMemoryBytes ?? null,
      });
      return;
    }`,
    );
    files.set(path, { type: workerAsset.type, raw: Buffer.from(src) });
  }

  for (const [path, asset] of [...files.entries()]) {
    if (path === "/control_vm.mjs" || path.endsWith("/control_vm.mjs")) {
      let csrc = asset.raw.toString("utf8");
      if (csrc.includes("  let closed = false;\n  return {")) {
        csrc = csrc
          .replace("  let closed = false;\n  return {", "  let closed = false;\n  const api = {")
          .replace("      vm.deinit();\n    },\n  };\n}", "      vm.deinit();\n    },\n  };\n  globalThis.__spireBenchControlVm = api;\n  return api;\n}");
        files.set(path, { type: asset.type, raw: Buffer.from(csrc) });
      }
    }
  }
}

function pageInit(maxMemoryBytes) {
  return `(() => {
    const NativeWorker = window.Worker;
    const targetMaxBytes = ${JSON.stringify(maxMemoryBytes)};
    let seq = 0;
    const pending = new Map();
    window.__spireBench = {
      popcornWorker: null,
      async probeWasm() {
        const w = this.popcornWorker;
        if (!w) return null;
        const id = ++seq;
        return new Promise((resolve) => {
          const timer = setTimeout(() => { pending.delete(id); resolve({ timeout: true }); }, 2500);
          pending.set(id, (reply) => { clearTimeout(timer); resolve(reply); });
          try { w.postMessage({ type: "__spire_mem_probe", id }); }
          catch (err) { clearTimeout(timer); pending.delete(id); resolve({ error: String(err) }); }
        });
      },
      async probeBeam() {
        const vm = globalThis.__spireBenchControlVm;
        if (!vm) return null;
        try {
          const res = await vm.controlTryCall(["memory_stats"], { timeoutMs: 3000 });
          const payload = res?.ok && res?.data ? res.data : res;
          return payload?.ok ? payload : null;
        } catch {
          return null;
        }
      },
    };
    window.Worker = class extends NativeWorker {
      constructor(url, opts) {
        super(url, opts);
        if (String(url).includes("/out/worker.mjs")) {
          window.__spireBench.popcornWorker = this;
          this.addEventListener("message", (event) => {
            if (event?.data?.type === "__spire_mem_probe_reply") {
              const fn = pending.get(event.data.id);
              if (fn) { pending.delete(event.data.id); fn(event.data); }
            }
          });
          const origPost = this.postMessage.bind(this);
          this.postMessage = (msg, ...rest) => {
            if (msg?.type === "popcorn:boot" && msg.payload && targetMaxBytes) {
              msg = { ...msg, payload: { ...msg.payload, maxMemoryBytes: targetMaxBytes } };
            }
            return origPost(msg, ...rest);
          };
        }
      }
    };
    Object.defineProperty(navigator, "clipboard", {
      value: { writeText: async () => { throw new Error("Clipboard unavailable in harness"); } }
    });
  })()`;
}

async function sampleTab(devtools, tab, label) {
  let cdp = {};
  try {
    const { metrics } = await devtools.call("Performance.getMetrics", {}, tab.sessionId);
    const map = Object.fromEntries(metrics.map(({ name, value }) => [name, value]));
    cdp = {
      jsHeapUsedBytes: map.JSHeapUsedSize ?? null,
      jsHeapTotalBytes: map.JSHeapTotalSize ?? null,
      domNodes: map.Nodes ?? null,
      jsEventListeners: map.JSEventListeners ?? null,
    };
  } catch {}

  let app = null;
  try {
    app = await devtools.evaluate(
      tab.sessionId,
      `(async () => {
        const wasm = await window.__spireBench?.probeWasm?.();
        const beam = await window.__spireBench?.probeBeam?.();
        const s = await window.swarmStatus?.();
        const experiments = s?.experiments ?? [];
        const totalResults = experiments.reduce((sum, e) => sum + (e.results?.length ?? 0), 0);
        const trainedRounds = experiments.filter((e) => Boolean(e.training)).length;
        const completedEvals = experiments.filter((e) => e.manifest.phase === "eval" && (e.results?.length ?? 0) >= e.manifest.chunk_count).length;
        const activeManifests = experiments.filter((e) => e.lifecycle.status === "active" && (e.results?.length ?? 0) < e.manifest.chunk_count).length;
        const trainingErrors = experiments.filter((e) => Boolean(e.trainingError)).map((e) => ({ id: e.manifest.id, err: e.trainingError }));
        let storage = null;
        try {
          const est = await navigator.storage?.estimate?.();
          if (est) storage = { usage: est.usage ?? null, quota: est.quota ?? null };
        } catch {}
        return {
          wasm,
          beam: beam ? {
            processCount: beam.process_count,
            totalBytes: beam.memory?.total ?? null,
            processesBytes: beam.memory?.processes ?? null,
            binaryBytes: beam.memory?.binary ?? null,
            maxQueueLen: Math.max(0, ...(beam.top_processes ?? []).map((p) => p.message_queue_len ?? 0)),
            top3: (beam.top_processes ?? []).slice(0, 3).map((p) => ({
              name: p.name, totalBytes: p.total_heap_bytes, q: p.message_queue_len,
            })),
          } : null,
          status: s ? {
            joined: s.joined,
            connected: s.connected,
            workers: s.workers,
            activeWorkers: s.activeWorkers,
            leaseCount: s.leaseCount,
            manifestCount: experiments.length,
            activeManifests,
            totalResults,
            trainedRounds,
            completedEvals,
            trainingActive: s.trainingActive,
            trainingErrors,
            replacementBoots: s.replacementBoots ?? 0,
            controlFailed: s.controlFailed,
            controlFailure: s.controlFailure ?? globalThis.__spireBenchControlVm?.diagnostics?.()?.trim() ?? null,
            error: s.error || null,
            sync: s.sync ?? null,
          } : null,
          storage,
        };
      })()`,
    );
  } catch (err) {
    app = { evalError: err.message };
  }
  return { label, at: new Date().toISOString(), cdp, ...app };
}

async function launchSeries(devtools, admin, { runs, rounds, sims, evals }) {
  await waitFor(
    () =>
      devtools.evaluate(
        admin.sessionId,
        `(() => {
          const b = document.querySelector("#new-experiment:enabled");
          if (!b) return false;
          b.click();
          return true;
        })()`,
      ),
    "new experiment button",
    30_000,
  );
  await devtools.evaluate(
    admin.sessionId,
    `(async () => {
      const fresh = document.querySelector('input[name="launch_mode"][value="fresh"]');
      if (!fresh.checked) {
        fresh.click();
        await Promise.resolve();
      }
      for (const [id, value] of Object.entries({
        runs: ${runs}, rounds: ${rounds}, simulations: ${sims},
        "eval-runs": ${evals}, width: 8, layers: 1, heads: 1,
      })) document.getElementById(id).value = value;
      document.querySelector("#launch").click();
    })()`,
  );
}

async function runReplayCheck(devtools, admin) {
  try {
    const result = await devtools.evaluate(
      admin.sessionId,
      `(async () => {
        const s = await window.swarmStatus();
        const candidate = [...(s.experiments ?? [])].reverse().find((e) => (e.results?.length ?? 0) > 0);
        if (!candidate) return { ok: false, reason: "no completed result yet" };
        document.querySelector("#show-experiments")?.click();
        await new Promise((r) => setTimeout(r, 150));
        const btn = document.querySelector('[data-replay-highlight]') || document.querySelector('[data-open-replay]');
        if (!btn) return { ok: true, skipped: "no highlight replay button visible", candidateId: candidate.manifest.id };
        btn.click();
        const deadline = Date.now() + 15_000;
        while (Date.now() < deadline) {
          const v = document.querySelector("#inspector-verification")?.textContent;
          if (v) {
            document.querySelector("#run-inspector button[aria-label='Close']")?.click();
            return { ok: true, verification: v.slice(0, 80), candidateId: candidate.manifest.id };
          }
          await new Promise((r) => setTimeout(r, 200));
        }
        document.querySelector("#run-inspector button[aria-label='Close']")?.click();
        return { ok: false, reason: "inspector timeout", candidateId: candidate.manifest.id };
      })()`,
    );
    return result;
  } catch (err) {
    return { ok: false, reason: err.message };
  }
}

async function runInsightsCheck(devtools, admin) {
  try {
    const result = await devtools.evaluate(
      admin.sessionId,
      `(async () => {
        document.querySelector("#show-insights")?.click();
        await new Promise((r) => setTimeout(r, 300));
        const text = document.body.innerText;
        const hasInsights = text.includes("Insights") || text.includes("Training behavior");
        document.querySelector("#show-experiments")?.click();
        return { ok: hasInsights };
      })()`,
    );
    return result;
  } catch (err) {
    return { ok: false, reason: err.message };
  }
}

const files = await loadSwarmAssets(values["skip-build"]);
instrumentAssets(files);
const engineMeta = JSON.parse(await readFile(new URL("./engine-version.json", import.meta.url), "utf8"));

const report = {
  startedAt: new Date().toISOString(),
  commit: execFileSync("git", ["rev-parse", "HEAD"], { encoding: "utf8" }).trim(),
  engineVersion: engineMeta.engine_version,
  host: {
    platform: platform(), arch: arch(), cpu: cpus()[0]?.model,
    logicalCpus: cpus().length, memoryBytes: totalmem(),
  },
  config: { durationMin, sampleSec, runsPerRound, roundsPerSeries, simulations, evalRuns },
  events: [],
  samples: [],
};

const service = await serve(files, { attach: attachRelay });
try {
  await withChrome(
    values.chrome,
    async (devtools, browser) => {
      report.browser = browser.product;
      const room = "m8-endurance";

      // 1. Admin (256M desktop ceiling)
      const adminUrl = new URL("/control.html", service.origin);
      adminUrl.searchParams.set("room", room);
      const admin = await devtools.open(adminUrl.href, undefined, { init: pageInit(256 * 1024 * 1024) });
      await devtools.call("Performance.enable", {}, admin.sessionId);
      await waitFor(async () => {
        const s = await devtools.evaluate(admin.sessionId, "window.swarmStatus()");
        return s.joined && s.canSign && s.engineVersion;
      }, "admin joins");
      await devtools.evaluate(admin.sessionId, 'document.querySelector("#show-swarm").click()');
      const workerUrl = await waitFor(async () => {
        await devtools.evaluate(admin.sessionId, 'document.querySelector("#invite").click()');
        return devtools.evaluate(admin.sessionId, 'document.querySelector("#invite-url")?.value');
      }, "worker invite");
      await devtools.evaluate(admin.sessionId, 'document.querySelector("#show-experiments").click()');
      const pubKey = (await devtools.evaluate(admin.sessionId, "window.swarmStatus()")).publicKey;

      // 2. Contributor 1 (1 slot, 128M ceiling) & Contributor 2 (2 slots, 256M ceiling)
      const ctx1 = (await devtools.call("Target.createBrowserContext")).browserContextId;
      const ctx2 = (await devtools.call("Target.createBrowserContext")).browserContextId;
      const u1 = new URL(workerUrl);
      u1.searchParams.set("workers", "1");
      const u2 = new URL(workerUrl);
      u2.searchParams.set("workers", "2");
      let contrib1 = await devtools.open(u1.href, undefined, { browserContextId: ctx1, init: pageInit(128 * 1024 * 1024) });
      let contrib2 = await devtools.open(u2.href, undefined, { browserContextId: ctx2, init: pageInit(256 * 1024 * 1024) });
      await devtools.call("Performance.enable", {}, contrib1.sessionId);
      await devtools.call("Performance.enable", {}, contrib2.sessionId);

      await waitFor(async () => (await reports(devtools, [admin]))[0].activeWorkers === 3, "3 advertised slots", 60_000);

      // Launch 2 concurrent genuine series.
      await launchSeries(devtools, admin, { runs: runsPerRound, rounds: roundsPerSeries, sims: simulations, evals: evalRuns });
      await waitFor(async () => (await reports(devtools, [admin]))[0].experiments.length >= 1, "series 1 launched");
      await launchSeries(devtools, admin, { runs: runsPerRound, rounds: roundsPerSeries, sims: simulations, evals: evalRuns });
      await waitFor(async () => (await reports(devtools, [admin]))[0].experiments.length >= 2, "series 2 launched");
      report.events.push({ at: new Date().toISOString(), event: "launched_two_concurrent_series" });

      let lateObserver = null;
      let lateCtx = null;
      const startMs = Date.now();
      const endMs = startMs + durationMin * 60_000;
      const lateJoinAtMs = startMs + Math.min(10, Math.max(1, Math.floor(durationMin / 6))) * 60_000;
      const reconnectIntervalMs = Math.max(3, Math.floor(durationMin / 4)) * 60_000;
      let nextReconnectAt = startMs + reconnectIntervalMs;
      let nextUiCheckAt = startMs + Math.max(2, Math.floor(durationMin / 5)) * 60_000;
      let wave = 1;

      while (Date.now() < endMs) {
        const now = Date.now();
        const elapsedMin = (now - startMs) / 60_000;

        // Late-joining 64M mobile-budget observer
        if (!lateObserver && now >= lateJoinAtMs) {
          lateCtx = (await devtools.call("Target.createBrowserContext")).browserContextId;
          const obsUrl = `${service.origin}/?room=${room}&admin=${pubKey}`;
          lateObserver = await devtools.open(obsUrl, undefined, {
            browserContextId: lateCtx,
            init: pageInit(64 * 1024 * 1024),
          });
          await devtools.call("Performance.enable", {}, lateObserver.sessionId);
          report.events.push({ at: new Date().toISOString(), elapsedMin: +elapsedMin.toFixed(1), event: "late_observer_joined_64M" });
        }

        // Periodic contributor reconnect (close & reopen contributor-1)
        if (now >= nextReconnectAt && now < endMs - 3 * 60_000) {
          nextReconnectAt = now + reconnectIntervalMs;
          await devtools.close(contrib1).catch(() => {});
          await delay(3000);
          contrib1 = await devtools.open(u1.href, undefined, { browserContextId: ctx1, init: pageInit(128 * 1024 * 1024) });
          await devtools.call("Performance.enable", {}, contrib1.sessionId);
          report.events.push({ at: new Date().toISOString(), elapsedMin: +elapsedMin.toFixed(1), event: "contributor_1_reconnected" });
        }

        // Periodic replay inspection + behavioral analysis view check
        if (now >= nextUiCheckAt) {
          nextUiCheckAt = now + Math.max(4, Math.floor(durationMin / 5)) * 60_000;
          const replayRes = await runReplayCheck(devtools, admin);
          const insightsRes = await runInsightsCheck(devtools, admin);
          report.events.push({
            at: new Date().toISOString(),
            elapsedMin: +elapsedMin.toFixed(1),
            event: "periodic_ui_check",
            replay: replayRes,
            insights: insightsRes,
          });
        }

        const targets = [
          { label: "admin-256M", tab: admin },
          { label: "contrib1-128M-1slot", tab: contrib1 },
          { label: "contrib2-256M-2slot", tab: contrib2 },
          ...(lateObserver ? [{ label: "observer-64M", tab: lateObserver }] : []),
        ];
        const batch = [];
        for (const { label, tab } of targets) {
          const s = await sampleTab(devtools, tab, label);
          batch.push(s);
          report.samples.push(s);
        }

        const adminSt = batch[0]?.status;
        const line = `[${elapsedMin.toFixed(1)}m] results=${adminSt?.totalResults ?? "?"} trained=${adminSt?.trainedRounds ?? "?"} evals=${adminSt?.completedEvals ?? "?"} slots=${adminSt?.activeWorkers ?? "?"} leases=${adminSt?.leaseCount ?? "?"} ` +
          batch.map((b) => `${b.label}:lin=${b.wasm?.linearBytes ? (b.wasm.linearBytes / 1048576).toFixed(0) : "?"}M/beam=${b.beam?.totalBytes ? (b.beam.totalBytes / 1048576).toFixed(1) : "?"}M${b.status?.controlFailed ? "!FAIL" : ""}`).join(" ");
        console.log(line);

        // If all active series completed and we still have >5 min left, settle 60s idle then launch next wave.
        if (
          adminSt &&
          adminSt.activeManifests === 0 &&
          !adminSt.trainingActive &&
          now < endMs - 5 * 60_000
        ) {
          report.events.push({ at: new Date().toISOString(), elapsedMin: +elapsedMin.toFixed(1), event: `wave_${wave}_completed_idle_settle` });
          await delay(60_000);
          wave++;
          await launchSeries(devtools, admin, { runs: runsPerRound, rounds: roundsPerSeries, sims: simulations, evals: evalRuns });
          report.events.push({ at: new Date().toISOString(), elapsedMin: +((Date.now() - startMs) / 60_000).toFixed(1), event: `wave_${wave}_launched` });
        }

        await writeFile(outputPath, JSON.stringify(report, null, 2) + "\n");
        const failedPeers = batch.filter((b) => b.status?.controlFailed);
        if (failedPeers.length) {
          for (const fp of failedPeers) {
            console.log(`[${elapsedMin.toFixed(1)}m] FAILURE on ${fp.label}: ${fp.status?.controlFailure ?? fp.status?.error}`);
            report.events.push({
              at: new Date().toISOString(),
              elapsedMin: +elapsedMin.toFixed(1),
              event: "control_failure_detected",
              peer: fp.label,
              controlFailure: fp.status?.controlFailure ?? null,
              error: fp.status?.error ?? null,
            });
          }
          // If only the 64M observer failed, test reload recovery and continue the 60m trial.
          if (failedPeers.every((fp) => fp.label === "observer-64M") && lateObserver) {
            await devtools.close(lateObserver).catch(() => {});
            const obsUrl = `${service.origin}/?room=${room}&admin=${pubKey}`;
            lateObserver = await devtools.open(obsUrl, undefined, {
              browserContextId: lateCtx,
              init: pageInit(64 * 1024 * 1024),
            });
            await devtools.call("Performance.enable", {}, lateObserver.sessionId);
            report.events.push({ at: new Date().toISOString(), elapsedMin: +elapsedMin.toFixed(1), event: "observer_64M_reloaded_after_failure" });
          } else {
            break;
          }
        }
        await delay(sampleSec * 1000);
      }

      // Final 60s idle settle sample
      await delay(Math.min(60, sampleSec * 2) * 1000);
      for (const [label, tab] of [
        ["admin-256M", admin],
        ["contrib1-128M-1slot", contrib1],
        ["contrib2-256M-2slot", contrib2],
        ...(lateObserver ? [["observer-64M", lateObserver]] : []),
      ]) {
        report.samples.push(await sampleTab(devtools, tab, label));
      }

      report.finishedAt = new Date().toISOString();
      await writeFile(outputPath, JSON.stringify(report, null, 2) + "\n");

      await devtools.call("Target.disposeBrowserContext", { browserContextId: ctx1 }).catch(() => {});
      await devtools.call("Target.disposeBrowserContext", { browserContextId: ctx2 }).catch(() => {});
      if (lateCtx) await devtools.call("Target.disposeBrowserContext", { browserContextId: lateCtx }).catch(() => {});
    },
    { timeoutMs: (durationMin + 10) * 60_000 },
  );
} finally {
  for (const socket of service.relay.clients) socket.terminate();
  service.relay.close();
  service.server.closeAllConnections();
  service.server.close();
}
