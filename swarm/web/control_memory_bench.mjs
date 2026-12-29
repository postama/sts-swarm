import { otpControlVm, otpWireMessage } from "./otp_bridge.mjs";
import assert from "node:assert/strict";
import { execFileSync } from "node:child_process";
import { readFile, writeFile } from "node:fs/promises";
import { arch, cpus, platform, totalmem } from "node:os";
import { setTimeout as delay } from "node:timers/promises";
import { parseArgs } from "node:util";
import { attachRelay } from "../signaling/local.mjs";
import { launchCampaign, openAdmin, reports, waitFor, withChrome } from "./chrome.mjs";
import { loadSwarmAssets, serve } from "./hosting.mjs";
import { pinAuthority, signAdmin, toHex } from "./protocol.mjs";

const { values } = parseArgs({
  options: {
    scenario: { type: "string", default: "capacity" },
    memory: { type: "string", default: "128M" },
    slots: { type: "string", default: "1,2" },
    "local-slots": { type: "string", default: "0" },
    runs: { type: "string", default: "1024" },
    rounds: { type: "string", default: "1" },
    series: { type: "string", default: "1" },
    simulations: { type: "string", default: "1" },
    "eval-runs": { type: "string", default: "0" },
    "sample-ms": { type: "string", default: "2000" },
    duration: { type: "string", default: "90" },
    "settle-sec": { type: "string", default: "15" },
    "late-join-at": { type: "string", default: "" },
    "sync-counts": { type: "string", default: "1024,2048,4096" },
    "skip-build": { type: "boolean" },
    "beam-stats": { type: "boolean" },
    chrome: { type: "string" },
    output: { type: "string" },
  },
});

const scenario = values.scenario;
const memorySpec = values.memory;
const memoryBytes = parseMemorySpec(memorySpec);
const slots = values.slots ? values.slots.split(",").filter(Boolean).map(Number) : [];
const localSlots = Number(values["local-slots"]);
const runs = Number(values.runs);
const rounds = Number(values.rounds);
const seriesCount = Number(values.series);
const simulations = Number(values.simulations);
const evalRuns = Number(values["eval-runs"]);
const sampleMs = Number(values["sample-ms"]);
const durationSec = Number(values.duration);
const settleSec = Number(values["settle-sec"]);
const lateJoinAt = values["late-join-at"] ? Number(values["late-join-at"]) : null;
const syncCounts = values["sync-counts"].split(",").filter(Boolean).map(Number);
const enableBeamStats = Boolean(values["beam-stats"]);

assert(
  ["capacity", "idle", "fixture-matrix", "sync-scale", "train-worker"].includes(scenario),
  `Unknown --scenario ${scenario}`,
);
assert(Number.isInteger(localSlots) && localSlots >= 0);
assert(Number.isInteger(runs) && runs >= 1 && runs <= 1024);
assert(Number.isInteger(rounds) && rounds >= 1);
assert(Number.isInteger(seriesCount) && seriesCount >= 1);
assert(Number.isInteger(simulations) && simulations >= 1);
assert(Number.isInteger(evalRuns) && evalRuns >= 0);
assert(Number.isInteger(sampleMs) && sampleMs >= 250);
assert(durationSec > 0);
assert(slots.every((n) => Number.isInteger(n) && n > 0));

function parseMemorySpec(spec) {
  const match = /^(\d+)([MG])$/.exec(spec);
  assert(match, `Invalid --memory value "${spec}" (expected e.g. 64M, 128M, 256M, 512M, 1G)`);
  const amount = Number(match[1]);
  const unit = match[2] === "G" ? 1024 * 1024 * 1024 : 1024 * 1024;
  const bytes = amount * unit;
  assert(bytes >= 64 * 1024 * 1024 && bytes <= 2 * 1024 * 1024 * 1024 && bytes % 65536 === 0);
  return bytes;
}

// Instrument the served Popcorn worker in-memory (without modifying production files or engine_version)
// so we can read exact WASM linear memory size and override maxMemoryBytes cleanly.
function instrumentAssets(files) {
  const workerAssets = [...files].filter(([path]) => path === "/out/worker.mjs" || path.endsWith("/out/worker.mjs"));
  assert(workerAssets.length > 0, "Missing Popcorn worker in swarm assets");
  const memAnchor = "moduleConfig.wasmMemory = new WebAssembly.Memory({";
  const dispatchAnchor = "async function dispatch(event) {";
  for (const [path, workerAsset] of workerAssets) {
    let workerSource = workerAsset.raw.toString("utf8");
    assert(workerSource.includes(memAnchor), `Could not locate wasmMemory creation in ${path}`);
    workerSource = workerSource.replace(
      memAnchor,
      `self.__spireMaxMemoryBytes = opts.maxMemoryBytes; moduleConfig.wasmMemory = self.__spireWasmMemory = new WebAssembly.Memory({`,
    );
    assert(workerSource.includes(dispatchAnchor), `Could not locate dispatch(event) in ${path}`);
    workerSource = workerSource.replace(
      dispatchAnchor,
      `async function dispatch(event) {
    if (event?.data?.type === "__spire_mem_probe") {
      self.postMessage({
        type: "__spire_mem_probe_reply",
        id: event.data.id,
        linearBytes: self.__spireWasmMemory?.buffer?.byteLength ?? null,
        maxBytes: self.__spireMaxMemoryBytes ?? null,
        workerJsHeapUsed: self.performance?.memory?.usedJSHeapSize ?? null,
        workerJsHeapTotal: self.performance?.memory?.totalJSHeapSize ?? null,
      });
      return;
    }`,
    );
    files.set(path, { type: workerAsset.type, raw: Buffer.from(workerSource) });
  }

  // Also instrument control_vm.mjs in memory to expose the controlVm handle for optional BEAM stats
  // without altering production code or engine_version.
  for (const [path, asset] of [...files.entries()]) {
    if (path === "/control_vm.mjs" || path.endsWith("/control_vm.mjs")) {
      let src = asset.raw.toString("utf8");
      const retAnchor = "  let closed = false;\n  return {";
      if (src.includes(retAnchor)) {
        src = src.replace(
          retAnchor,
          `  let closed = false;
  const api = {`,
        );
        src = src.replace(
          "      vm.deinit();\n    },\n  };\n}",
          `      vm.deinit();
    },
  };
  globalThis.__spireBenchControlVm = api;
  return api;
}`,
        );
        files.set(path, { type: asset.type, raw: Buffer.from(src) });
      }
    }
  }
}

function pageInitScript(maxMemBytes) {
  return `(() => {
    const NativeWorker = window.Worker;
    const targetMaxBytes = ${JSON.stringify(maxMemBytes)};
    const enableBeamStats = ${JSON.stringify(enableBeamStats)};
    let probeSeq = 0;
    const pendingProbes = new Map();
    window.__spireBench = {
      popcornWorker: null,
      computeWorkers: 0,
      trainWorkers: 0,
      maxMemoryBytes: targetMaxBytes,
      async probeWasm() {
        const w = this.popcornWorker;
        if (!w) return null;
        const id = ++probeSeq;
        return new Promise((resolve) => {
          const timer = setTimeout(() => {
            pendingProbes.delete(id);
            resolve({ timeout: true });
          }, 2000);
          pendingProbes.set(id, (reply) => {
            clearTimeout(timer);
            resolve(reply);
          });
          try {
            w.postMessage({ type: "__spire_mem_probe", id });
          } catch (err) {
            clearTimeout(timer);
            pendingProbes.delete(id);
            resolve({ error: String(err) });
          }
        });
      },
      async probeBeam() {
        if (!enableBeamStats) return null;
        const vm = globalThis.__spireBenchControlVm;
        if (!vm) return null;
        try {
          const res = await vm.controlTryCall(["memory_stats"], { timeoutMs: 2500 });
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
        const href = String(url);
        if (href.includes("/out/worker.mjs")) {
          window.__spireBench.popcornWorker = this;
          this.addEventListener("message", (event) => {
            if (event?.data?.type === "__spire_mem_probe_reply") {
              const fn = pendingProbes.get(event.data.id);
              if (fn) {
                pendingProbes.delete(event.data.id);
                fn(event.data);
              }
            }
          });
          const origPost = this.postMessage.bind(this);
          this.postMessage = (msg, ...rest) => {
            if (msg && msg.type === "popcorn:boot" && msg.payload && targetMaxBytes) {
              msg = { ...msg, payload: { ...msg.payload, maxMemoryBytes: targetMaxBytes } };
            }
            return origPost(msg, ...rest);
          };
        } else if (href.includes("tactical_experience_worker")) {
          window.__spireBench.computeWorkers++;
        } else if (href.includes("train_worker")) {
          window.__spireBench.trainWorkers++;
        }
      }
    };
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
      taskDurationSec: map.TaskDuration ?? null,
    };
  } catch {
    // Tab may have closed or crashed.
  }

  let app = null;
  try {
    app = await devtools.evaluate(
      tab.sessionId,
      `(async () => {
        const wasm = await window.__spireBench?.probeWasm?.();
        const beam = await window.__spireBench?.probeBeam?.();
        let status = null;
        if (window.swarmStatus) {
          const s = await window.swarmStatus();
          const experiments = s.experiments ?? [];
          const totalResults = experiments.reduce((sum, e) => sum + (e.results?.length ?? 0), 0);
          const completedRounds = experiments.filter((e) => (e.results?.length ?? 0) >= e.manifest.chunk_count).length;
          status = {
            peerId: s.peerId,
            joined: s.joined,
            connected: s.connected,
            workers: s.workers,
            activeWorkers: s.activeWorkers,
            leaseCount: s.leaseCount,
            applyingSync: s.applyingSync,
            manifestCount: experiments.length,
            completedRounds,
            totalResults,
            trainingActive: s.trainingActive,
            controlFailed: s.controlFailed,
            controlFailure: s.controlFailure ?? null,
            error: s.error || null,
            sync: s.sync ?? null,
          };
        }
        let storage = null;
        try {
          if (navigator.storage?.estimate) {
            const est = await navigator.storage.estimate();
            storage = { usage: est.usage ?? null, quota: est.quota ?? null };
          }
        } catch {}
        return { wasm, beam, status, storage };
      })()`,
    );
  } catch (error) {
    app = { evalError: error.message };
  }

  return {
    label,
    atMs: Date.now(),
    cdp,
    wasm: app?.wasm ?? null,
    beam: app?.beam ?? null,
    status: app?.status ?? null,
    storage: app?.storage ?? null,
    evalError: app?.evalError ?? null,
  };
}

function summarizeTimeline(samples) {
  const byLabel = new Map();
  for (const s of samples) {
    const list = byLabel.get(s.label) ?? [];
    list.push(s);
    byLabel.set(s.label, list);
  }
  const summary = {};
  for (const [label, list] of byLabel) {
    const linear = list.map((x) => x.wasm?.linearBytes).filter((v) => typeof v === "number");
    const jsUsed = list.map((x) => x.cdp?.jsHeapUsedBytes).filter((v) => typeof v === "number");
    const beamTotal = list.map((x) => x.beam?.memory?.total).filter((v) => typeof v === "number");
    const beamProcs = list.map((x) => x.beam?.memory?.processes).filter((v) => typeof v === "number");
    const beamBins = list.map((x) => x.beam?.memory?.binary).filter((v) => typeof v === "number");
    const maxQueue = list
      .flatMap((x) => (x.beam?.top_processes ?? []).map((p) => p.message_queue_len ?? 0))
      .filter((v) => typeof v === "number");
    const results = list.map((x) => x.status?.totalResults).filter((v) => typeof v === "number");
    const failure = list.find((x) => x.status?.controlFailed || x.status?.controlFailure);
    summary[label] = {
      samples: list.length,
      initialLinearBytes: linear[0] ?? null,
      peakLinearBytes: linear.length ? Math.max(...linear) : null,
      finalLinearBytes: linear.at(-1) ?? null,
      maxMemoryBytes: list.find((x) => x.wasm?.maxBytes)?.wasm?.maxBytes ?? null,
      initialJsHeapBytes: jsUsed[0] ?? null,
      peakJsHeapBytes: jsUsed.length ? Math.max(...jsUsed) : null,
      finalJsHeapBytes: jsUsed.at(-1) ?? null,
      peakBeamTotalBytes: beamTotal.length ? Math.max(...beamTotal) : null,
      finalBeamTotalBytes: beamTotal.at(-1) ?? null,
      peakBeamProcessesBytes: beamProcs.length ? Math.max(...beamProcs) : null,
      peakBeamBinaryBytes: beamBins.length ? Math.max(...beamBins) : null,
      maxProcessQueueLen: maxQueue.length ? Math.max(...maxQueue) : null,
      maxResultsObserved: results.length ? Math.max(...results) : null,
      failed: Boolean(failure),
      failureAtResults: failure?.status?.totalResults ?? null,
      failureMessage: failure?.status?.controlFailure ?? failure?.status?.error ?? null,
    };
  }
  return summary;
}

async function openInstrumentedAdmin(devtools, origin, room) {
  const url = new URL("/control.html", origin);
  url.searchParams.set("room", room);
  const tab = await devtools.open(url.href, undefined, {
    init: `${pageInitScript(memoryBytes)}; Object.defineProperty(navigator, "clipboard", {
      value: { writeText: async () => { throw new Error("Clipboard unavailable in harness"); } }
    });`,
  });
  await devtools.call("Performance.enable", {}, tab.sessionId);
  await waitFor(async () => {
    const report = await devtools.evaluate(tab.sessionId, "window.swarmStatus()");
    return report.joined && report.canSign && report.engineVersion;
  }, "control plane joins as admin");
  await devtools.evaluate(tab.sessionId, 'document.querySelector("#show-swarm").click()');
  const workerUrl = await waitFor(async () => {
    await devtools.evaluate(tab.sessionId, 'document.querySelector("#invite").click()');
    return devtools.evaluate(tab.sessionId, 'document.querySelector("#invite-url")?.value');
  }, "worker invite");
  await devtools.evaluate(tab.sessionId, 'document.querySelector("#show-experiments").click()');
  return { tab, workerUrl };
}

async function runCapacityScenario(devtools, origin) {
  const timeline = [];
  const { tab: admin, workerUrl } = await openInstrumentedAdmin(devtools, origin, "mem-capacity");
  const tracked = [{ label: "admin", tab: admin }];
  timeline.push(await sampleTab(devtools, admin, "admin"));

  const contexts = [];
  for (let i = 0; i < slots.length; i++) {
    const count = slots[i];
    const { browserContextId } = await devtools.call("Target.createBrowserContext");
    contexts.push(browserContextId);
    const url = new URL(workerUrl);
    url.searchParams.set("workers", String(count));
    const tab = await devtools.open(url.href, undefined, {
      browserContextId,
      init: pageInitScript(memoryBytes),
    });
    await devtools.call("Performance.enable", {}, tab.sessionId);
    tracked.push({ label: `contributor-${i + 1}-${count}slot`, tab });
  }

  if (localSlots > 0) {
    await devtools.evaluate(admin.sessionId, 'document.querySelector("#show-swarm").click()');
    await waitFor(
      () => devtools.evaluate(admin.sessionId, '!!document.querySelector("#start-contributing:enabled")'),
      "contribution controls",
    );
    await devtools.evaluate(
      admin.sessionId,
      `{
        const input = document.querySelector("#worker-count");
        input.value = "${localSlots}";
        input.dispatchEvent(new Event("change", { bubbles: true }));
        document.querySelector("#start-contributing").click();
      }`,
    );
    await devtools.evaluate(admin.sessionId, 'document.querySelector("#show-experiments").click()');
  }

  const expectedSlots = slots.reduce((sum, n) => sum + n, localSlots);
  if (expectedSlots > 0) {
    try {
      await waitFor(
        async () => (await reports(devtools, [admin]))[0].activeWorkers === expectedSlots,
        "advertised slots",
        60_000,
      );
    } catch (err) {
      const diag = await Promise.all(tracked.map(({ label, tab }) => sampleTab(devtools, tab, label)));
      throw new Error(`${err.message}: ${JSON.stringify(diag.map((d) => ({ label: d.label, status: d.status, evalError: d.evalError })))}`);
    }
  }

  for (const { label, tab } of tracked) timeline.push(await sampleTab(devtools, tab, label));

  // Launch requested number of concurrent series.
  for (let s = 0; s < seriesCount; s++) {
    await waitFor(
      () =>
        devtools.evaluate(
          admin.sessionId,
          `(() => {
            const launch = document.querySelector("#new-experiment:enabled");
            if (!launch) return false;
            launch.click();
            return true;
          })()`,
        ),
      `new experiment button for series ${s + 1}`,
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
          runs: ${runs}, rounds: ${rounds}, simulations: ${simulations},
          "eval-runs": ${evalRuns}, width: 8, layers: 1, heads: 1,
        })) document.getElementById(id).value = value;
        document.querySelector("#launch").click();
      })()`,
    );
    await waitFor(
      async () => (await reports(devtools, [admin]))[0].experiments.length >= s + 1,
      `series ${s + 1} launched`,
    );
  }

  for (const { label, tab } of tracked) timeline.push(await sampleTab(devtools, tab, label));

  let lateJoined = false;
  const startedAt = Date.now();
  const deadline = startedAt + durationSec * 1000;
  let completedAt = null;
  const targetTotalResults = runs * rounds * seriesCount + evalRuns * rounds * seriesCount;

  while (Date.now() < deadline) {
    const batch = [];
    for (const { label, tab } of tracked) {
      const sample = await sampleTab(devtools, tab, label);
      timeline.push(sample);
      batch.push(sample);
    }

    const adminSample = batch[0];
    const currentResults = adminSample?.status?.totalResults ?? 0;

    if (!lateJoined && lateJoinAt !== null && currentResults >= lateJoinAt) {
      lateJoined = true;
      const { browserContextId } = await devtools.call("Target.createBrowserContext");
      contexts.push(browserContextId);
      const pubKey = (await devtools.evaluate(admin.sessionId, "window.swarmStatus()")).publicKey;
      const obsUrl = `${origin}/?room=mem-capacity&admin=${pubKey}`;
      const obsTab = await devtools.open(obsUrl, undefined, {
        browserContextId,
        init: pageInitScript(memoryBytes),
      });
      await devtools.call("Performance.enable", {}, obsTab.sessionId);
      tracked.push({ label: "late-observer", tab: obsTab });
    }

    const allContributorsFailed =
      tracked.length > 1 &&
      batch.slice(1).every((s) => s.status?.controlFailed || s.status?.activeWorkers === 0 && s.status?.workers === 0 && s.status?.controlFailure);
    if (allContributorsFailed) break;

    if (!completedAt && currentResults >= targetTotalResults && !adminSample?.status?.trainingActive) {
      completedAt = Date.now();
      break;
    }

    await delay(sampleMs);
  }

  // Idle settle period after completion or failure.
  if (settleSec > 0) {
    await delay(settleSec * 1000);
    for (const { label, tab } of tracked) timeline.push(await sampleTab(devtools, tab, label));
  }

  for (const browserContextId of contexts) {
    await devtools.call("Target.disposeBrowserContext", { browserContextId }).catch(() => {});
  }

  return {
    scenario: "capacity",
    memorySpec,
    memoryBytes,
    elapsedSec: (Date.now() - startedAt) / 1000,
    completed: Boolean(completedAt),
    summary: summarizeTimeline(timeline),
    timeline,
  };
}

async function runIdleScenario(devtools, origin) {
  const timeline = [];
  const { tab: admin } = await openInstrumentedAdmin(devtools, origin, "mem-idle");
  const { browserContextId } = await devtools.call("Target.createBrowserContext");
  const pubKey = (await devtools.evaluate(admin.sessionId, "window.swarmStatus()")).publicKey;
  const observer = await devtools.open(`${origin}/?room=mem-idle&admin=${pubKey}`, undefined, {
    browserContextId,
    init: pageInitScript(memoryBytes),
  });
  await devtools.call("Performance.enable", {}, observer.sessionId);
  await waitFor(async () => (await reports(devtools, [admin]))[0].connected === 1, "idle observer connected");

  const deadline = Date.now() + Math.min(durationSec, 30) * 1000;
  while (Date.now() < deadline) {
    timeline.push(await sampleTab(devtools, admin, "admin"));
    timeline.push(await sampleTab(devtools, observer, "observer"));
    await delay(sampleMs);
  }
  await devtools.call("Target.disposeBrowserContext", { browserContextId }).catch(() => {});
  return {
    scenario: "idle",
    memorySpec,
    memoryBytes,
    summary: summarizeTimeline(timeline),
    timeline,
  };
}

// Protocol-fixture isolation matrix: holds total accepted results constant (1024) while varying
// rounds/series, plus sync, reload, reconnect, and retention-window advancement.
async function runFixtureMatrixScenario(devtools, origin) {
  const results = [];
  const shapes = [
    { name: "1-series-1x1024", series: 1, rounds: 1, chunkCount: 1024 },
    { name: "1-series-4x256", series: 1, rounds: 4, chunkCount: 256 },
    { name: "1-series-16x64", series: 1, rounds: 16, chunkCount: 64 },
    { name: "4-series-4x256", series: 4, rounds: 1, chunkCount: 256 },
  ];

  const keys = await crypto.subtle.generateKey("Ed25519", true, ["sign", "verify"]);
  const pubHex = toHex(await crypto.subtle.exportKey("raw", keys.publicKey));
  const engineVersion = JSON.parse(await readFile(new URL("./engine-version.json", import.meta.url), "utf8")).engine_version;

  async function buildMessages(room, { series, rounds: roundCount, chunkCount }) {
    const messages = [];
    for (let s = 0; s < series; s++) {
      const seriesId = `fx-s${s + 1}`;
      for (let r = 1; r <= roundCount; r++) {
        const manifest = await signAdmin(otpControlVm, 
          "manifest",
          {
            id: `${seriesId}:${r}`,
            series_id: seriesId,
            round: r,
            rounds: roundCount,
            phase: "train",
            workload: "campaign_self_play",
            start_seed: 1000 + s * 100_000 + (r - 1) * chunkCount,
            chunk_size: 1,
            chunk_count: chunkCount,
            engine_version: engineVersion,
            model_revision: String(r).padStart(64, "0"),
            simulations: 1,
            ascension: 0,
            width: 8,
            heads: 1,
            layers: 1,
            learning_rate: 0.001,
            eval_runs: 0,
            character: "all",
            strategic_replay_rounds: 1,
            tactical_replay_rounds: 3,
          },
          room,
          keys.privateKey,
        );
        messages.push(manifest);
        for (let c = 0; c < chunkCount; c++) {
          const digestHex = ((s * 10000 + r * 1024 + c) >>> 0).toString(16).padStart(64, "a");
          messages.push(
            await otpWireMessage("result", {
              manifest_id: manifest.id,
              chunk_index: c,
              peer_id: "fixture-worker",
              digest: digestHex,
              summary: {
                count: 1, wins: c % 2, losses: 1 - (c % 2), truncated: 0, hp: 20, decisions: 18,
                act_ii: 0, act_iii: 0, total_floors: 5, combats: 3, combat_wins: 2,
                combat_hp: 40, combat_deck_size: 12, card_claims: 1, card_skips: 1,
              },
            }),
          );
        }
        if (r < roundCount) {
          const training = await signAdmin(otpControlVm, 
            "training",
            {
              manifest_id: manifest.id,
              model_revision: String(r + 1).padStart(64, "0"),
              analytics_revision: String(r + 100).padStart(64, "b"),
              initial_loss: 1.2,
              epochs: [[1.1, 10], [1.0, 10], [0.9, 10]],
              examples: chunkCount * 10,
              optimizer_steps: r * 10,
              strategic_initial_loss: 0.5,
              strategic_epochs: [[0.4, 5], [0.35, 5], [0.3, 5]],
              strategic_examples: chunkCount * 4,
              strategic_optimizer_steps: r * 4,
            },
            room,
            keys.privateKey,
          );
          messages.push(training);
        }
      }
    }
    return messages;
  }

  for (const shape of shapes) {
    const room = `fx-${shape.name}`;
    const messages = await buildMessages(room, shape);
    const { browserContextId } = await devtools.call("Target.createBrowserContext");
    const tab = await devtools.open(`${origin}/fixture.html`, undefined, {
      browserContextId,
      init: pageInitScript(memoryBytes),
    });
    await devtools.call("Performance.enable", {}, tab.sessionId);

    const measurement = await devtools.evaluate(
      tab.sessionId,
      `(async () => {
        const { bootControlVm } = await import("/control_vm.mjs");
        const { LocalStore } = await import("/local_store.mjs");
        const vm = await bootControlVm({ maxMemory: { mobile: ${JSON.stringify(memorySpec)}, desktop: ${JSON.stringify(memorySpec)} } });
        await vm.controlCall(["configure_replica", ${JSON.stringify(room)}, ${JSON.stringify(pubHex)}, ${JSON.stringify(engineVersion)}], { timeoutMs: 15_000 });
        await vm.call("spire_swarm_session", ["configure", { can_sign: true, auto_tick: true }], { timeoutMs: 15_000 });
        await vm.controlCall(["scheduler_start", "fixture-worker", ${JSON.stringify(engineVersion)}, 2], { timeoutMs: 15_000 });

        const snap = async (phase) => ({
          phase,
          wasm: await window.__spireBench.probeWasm(),
          beam: await window.__spireBench.probeBeam(),
        });
        const points = [await snap("boot")];
        const msgs = ${JSON.stringify(messages)};
        const t0 = performance.now();
        let failed = null;
        try {
          for (let i = 0; i < msgs.length; i++) {
            const m = msgs[i];
            const now = Date.now();
            const res = await vm.controlCall(["apply_message", m, now], { timeoutMs: 15_000 });
            if (!res?.ok) throw new Error("apply_message failed: " + JSON.stringify(res));
            await vm.call("spire_swarm_session", ["record_messages", [[m, now]], "other-peer"], { timeoutMs: 15_000 });
            if (m.type === "manifest") {
              await vm.controlCast(["scheduler_model_ready", m.id, now]);
            }
            if ((i + 1) % 256 === 0) {
              await vm.controlCast(["scheduler_wake"]);
              points.push(await snap("after-" + (i + 1)));
            }
          }
          points.push(await snap("applied-all"));
          // Exercise repeated scheduler wakes (as happens during live self-play).
          for (let w = 0; w < 20; w++) {
            await vm.controlCast(["scheduler_wake"]);
          }
          await new Promise((r) => setTimeout(r, 2000));
          points.push(await snap("after-20-wakes"));
          // Exercise anti-entropy delta generation for a fresh peer.
          const emptySync = { type: "sync", protocol_version: 3, manifests: {} };
          let deltaCursor = null;
          let deltaCount = 0;
          do {
            let cursor = null;
            if (deltaCursor !== null) {
              if (
                !Array.isArray(deltaCursor) ||
                deltaCursor.length !== 3
              ) {
                throw new Error("invalid delta_chunk cursor: " + JSON.stringify(deltaCursor));
              }
              const [id, stage, index] = deltaCursor;
              if (
                typeof id !== "string" ||
                !["manifest", "lifecycle", "results", "training"].includes(stage) ||
                !Number.isInteger(index)
              ) {
                throw new Error("invalid delta_chunk cursor: " + JSON.stringify(deltaCursor));
              }
              cursor = vm.tuple(id, vm.atom(stage), index);
            }
            const delta = await vm.call(
              "spire_swarm_replica",
              vm.tuple(vm.atom("delta_chunk"), emptySync, cursor, 64),
              { timeoutMs: 30_000 },
            );
            if (!Array.isArray(delta) || delta[0] !== "ok") {
              throw new Error("delta_chunk failed: " + JSON.stringify(delta));
            }
            deltaCount += delta[1].length;
            deltaCursor = delta[2];
          } while (deltaCursor !== null);
          points.push({ ...(await snap("after-delta")), deltaCount });
          // Exercise session tick (retention / pruning check).
          const tickActions = await vm.call("spire_swarm_session", ["obsolete_blobs"], { timeoutMs: 15_000 });
          points.push({ ...(await snap("after-obsolete-check")), obsoleteCount: tickActions?.length ?? null });
          // Idle settle.
          await new Promise((r) => setTimeout(r, 5000));
          points.push(await snap("settled-5s"));
        } catch (err) {
          failed = { message: err.message, diagnostics: vm.diagnostics().trim() };
        }
        vm.deinit();
        return { elapsedMs: performance.now() - t0, messageCount: msgs.length, failed, points };
      })()`,
    );

    results.push({ ...shape, fixture: true, ...measurement });
    await devtools.call("Target.disposeBrowserContext", { browserContextId }).catch(() => {});
  }

  return {
    scenario: "fixture-matrix",
    fixture: true,
    memorySpec,
    memoryBytes,
    results,
  };
}

async function runSyncScaleScenario(devtools, origin) {
  const keys = await crypto.subtle.generateKey("Ed25519", true, ["sign", "verify"]);
  const pubHex = toHex(await crypto.subtle.exportKey("raw", keys.publicKey));
  const engineVersion = JSON.parse(await readFile(new URL("./engine-version.json", import.meta.url), "utf8")).engine_version;
  const trials = [];

  for (const totalResults of syncCounts) {
    const room = `sync-scale-${totalResults}`;
    const roundCount = Math.ceil(totalResults / 1024);
    const messages = [];
    let remaining = totalResults;
    for (let r = 1; r <= roundCount; r++) {
      const chunkCount = Math.min(1024, remaining);
      remaining -= chunkCount;
      const manifest = await signAdmin(otpControlVm, 
        "manifest",
        {
          id: `sync:${r}`,
          series_id: "sync",
          round: r,
          rounds: roundCount,
          phase: "train",
          workload: "campaign_self_play",
          start_seed: 100 + (r - 1) * 1024,
          chunk_size: 1,
          chunk_count: chunkCount,
          engine_version: engineVersion,
          model_revision: String(r).padStart(64, "0"),
          simulations: 1,
          ascension: 0,
          width: 8,
          heads: 1,
          layers: 1,
          learning_rate: 0.001,
          eval_runs: 0,
          character: "all",
          strategic_replay_rounds: 1,
          tactical_replay_rounds: 3,
        },
        room,
        keys.privateKey,
      );
      messages.push(manifest);
      for (let c = 0; c < chunkCount; c++) {
        messages.push(
          await otpWireMessage("result", {
            manifest_id: manifest.id,
            chunk_index: c,
            peer_id: "sender",
            digest: ((r * 2048 + c) >>> 0).toString(16).padStart(64, "c"),
            summary: {
              count: 1, wins: 1, losses: 0, truncated: 0, hp: 15, decisions: 12,
              act_ii: 0, act_iii: 0, total_floors: 4, combats: 2, combat_wins: 2,
              combat_hp: 30, combat_deck_size: 11, card_claims: 1, card_skips: 0,
            },
          }),
        );
      }
    }

    const ctxSender = (await devtools.call("Target.createBrowserContext")).browserContextId;
    const ctxReceiver = (await devtools.call("Target.createBrowserContext")).browserContextId;
    const senderTab = await devtools.open(`${origin}/fixture.html`, undefined, {
      browserContextId: ctxSender,
      init: pageInitScript(memoryBytes),
    });
    const receiverTab = await devtools.open(`${origin}/fixture.html`, undefined, {
      browserContextId: ctxReceiver,
      init: pageInitScript(memoryBytes),
    });
    await devtools.call("Performance.enable", {}, senderTab.sessionId);
    await devtools.call("Performance.enable", {}, receiverTab.sessionId);

    const setupPeer = async (tab, peerId, seedMessages) =>
      devtools.evaluate(
        tab.sessionId,
        `(async () => {
          const { bootControlVm } = await import("/control_vm.mjs");
          const { OtpMesh } = await import("/otp_mesh.mjs");
          const { LocalStore } = await import("/local_store.mjs");
          const vm = await bootControlVm({ maxMemory: { mobile: ${JSON.stringify(memorySpec)}, desktop: ${JSON.stringify(memorySpec)} } });
          await vm.controlCall(["configure_replica", ${JSON.stringify(room)}, ${JSON.stringify(pubHex)}, ${JSON.stringify(engineVersion)}], { timeoutMs: 15_000 });
          const store = new LocalStore({ room: ${JSON.stringify(room)}, publicHex: ${JSON.stringify(pubHex)}, engineVersion: ${JSON.stringify(engineVersion)} });
          const seed = ${JSON.stringify(seedMessages)};
          for (const m of seed) {
            await vm.controlCall(["apply_message", m, Date.now()], { timeoutMs: 15_000 });
          }
          const applied = [];
          let firstMetaAt = null;
          let syncCompleteAt = null;
          let meshError = null;
          const startedAt = performance.now();
          let mesh;
          const join = (id) => {
            mesh?.close();
            mesh = new OtpMesh({
              controlVm: vm,
              url: location.origin.replace(/^http/, "ws") + "/rooms/" + ${JSON.stringify(room)},
              getIceServers: async () => [],
              hello: { peer_id: id, runtime: "control_plane", workers: 0, engine_version: ${JSON.stringify(engineVersion)} },
              onChange() {},
              onError(err) { meshError = String(err?.message ?? err); },
              async persistSync(batch) {
                if (batch.length) await store.persist(batch);
                syncCompleteAt = performance.now() - startedAt;
              },
            });
          };
          vm.onEvent(({ event, source, changes, remote_id }) => {
            if (event !== "replica_changes" || source !== "sync") return;
            const messages = changes.filter(({ message, duplicate }) =>
              !duplicate && message.type !== "claim").map(({ message }) => message);
            if (messages.length && firstMetaAt === null) firstMetaAt = performance.now() - startedAt;
            for (const message of messages) applied.push(message.type);
            mesh.cacheSync(remote_id, messages);
          });
          join(${JSON.stringify(peerId)});
          window.__syncPeer = {
            status: () => ({
              joined: mesh.joined,
              ready: mesh.ready.size,
              applyingSync: mesh.applyingSync,
              appliedCount: applied.length,
              firstMetaMs: firstMetaAt,
              syncCompleteMs: syncCompleteAt,
              sync: mesh.sync,
              meshError,
              diagnostics: vm.diagnostics().trim(),
            }),
            reconnect: (id) => join(id),
            deinit: () => { mesh?.close(); vm.deinit(); },
          };
        })()`,
      );

    await setupPeer(senderTab, "sync-sender", messages);
    const senderBefore = await sampleTab(devtools, senderTab, "sender");
    await setupPeer(receiverTab, "sync-receiver", []);
    const receiverBefore = await sampleTab(devtools, receiverTab, "receiver");

    let catchupError = null;
    try {
      await waitFor(
        async () => {
          const st = await devtools.evaluate(receiverTab.sessionId, "window.__syncPeer.status()");
          if (st.meshError) throw new Error(st.meshError);
          return st.ready === 1 && !st.applyingSync && st.appliedCount >= messages.length;
        },
        `sync catch-up of ${totalResults} results`,
        60_000,
      );
    } catch (err) {
      catchupError = err.message;
    }

    const senderAfter = await sampleTab(devtools, senderTab, "sender");
    const receiverAfter = await sampleTab(devtools, receiverTab, "receiver");
    const receiverStatus = await devtools.evaluate(receiverTab.sessionId, "window.__syncPeer.status()").catch(() => null);
    const senderStatus = await devtools.evaluate(senderTab.sessionId, "window.__syncPeer.status()").catch(() => null);

    // Test repeated reconnect to check memory growth on duplicate/no-op sync.
    let reconnectAfter = null;
    if (!catchupError) {
      await devtools.evaluate(receiverTab.sessionId, 'window.__syncPeer.reconnect("sync-receiver-2")');
      await waitFor(
        async () => (await devtools.evaluate(receiverTab.sessionId, "window.__syncPeer.status()")).ready === 1,
        "reconnect sync",
        20_000,
      ).catch(() => {});
      reconnectAfter = await sampleTab(devtools, receiverTab, "receiver-after-reconnect");
    }

    await devtools.evaluate(senderTab.sessionId, "window.__syncPeer?.deinit()").catch(() => {});
    await devtools.evaluate(receiverTab.sessionId, "window.__syncPeer?.deinit()").catch(() => {});
    await devtools.call("Target.disposeBrowserContext", { browserContextId: ctxSender }).catch(() => {});
    await devtools.call("Target.disposeBrowserContext", { browserContextId: ctxReceiver }).catch(() => {});

    trials.push({
      totalResults,
      messageCount: messages.length,
      fixture: true,
      catchupError,
      receiverStatus,
      senderStatus,
      senderBefore,
      senderAfter,
      receiverBefore,
      receiverAfter,
      reconnectAfter,
    });
  }

  return {
    scenario: "sync-scale",
    fixture: true,
    memorySpec,
    memoryBytes,
    trials,
  };
}

async function runTrainWorkerScenario(devtools, origin) {
  // Run a genuine small campaign round on 1 slot, then measure train_worker.mjs memory stages.
  const { tab: admin, workerUrl } = await openInstrumentedAdmin(devtools, origin, "mem-train");
  const { browserContextId } = await devtools.call("Target.createBrowserContext");
  const url = new URL(workerUrl);
  url.searchParams.set("workers", "2");
  const workerTab = await devtools.open(url.href, undefined, {
    browserContextId,
    init: pageInitScript(memoryBytes),
  });
  await devtools.call("Performance.enable", {}, workerTab.sessionId);
  await waitFor(async () => (await reports(devtools, [admin]))[0].activeWorkers === 2, "train scenario slots");

  const trainRuns = Math.min(runs, 32);
  await launchCampaign(devtools, admin, trainRuns, { simulations });
  const samples = [];
  const deadline = Date.now() + Math.max(durationSec, 90) * 1000;
  let trained = false;
  while (Date.now() < deadline) {
    const s = await sampleTab(devtools, admin, "admin");
    samples.push(s);
    const st = await devtools.evaluate(admin.sessionId, "window.swarmStatus()");
    if (st.experiments?.[0]?.training) {
      trained = true;
      break;
    }
    await delay(500);
  }
  // Post-training GC settle sample.
  await delay(3000);
  samples.push(await sampleTab(devtools, admin, "admin-post-train"));
  await devtools.call("Target.disposeBrowserContext", { browserContextId }).catch(() => {});
  return {
    scenario: "train-worker",
    runs: trainRuns,
    simulations,
    trained,
    summary: summarizeTimeline(samples),
    samples,
  };
}

const files = await loadSwarmAssets(values["skip-build"]);
files.set("/fixture.html", {
  type: "text/html",
  raw: Buffer.from("<!doctype html><script>window.swarmStatus = () => ({})</script>"),
});
for (const name of ["local_store", "otp_mesh", "peer_blobs", "room_config"]) {
  if (!files.has(`/${name}.mjs`)) {
    files.set(`/${name}.mjs`, {
      type: "text/javascript",
      raw: await readFile(new URL(`./${name}.mjs`, import.meta.url)),
    });
  }
}
instrumentAssets(files);

const engineMeta = JSON.parse(await readFile(new URL("./engine-version.json", import.meta.url), "utf8"));
const report = {
  timestamp: new Date().toISOString(),
  commit: execFileSync("git", ["rev-parse", "HEAD"], { encoding: "utf8" }).trim(),
  dirty: Boolean(execFileSync("git", ["status", "--porcelain"], { encoding: "utf8" }).trim()),
  engineVersion: engineMeta.engine_version,
  rustWasmSha256: engineMeta.rust_wasm_sha256,
  host: {
    platform: platform(),
    arch: arch(),
    cpu: cpus()[0]?.model,
    logicalCpus: cpus().length,
    memoryBytes: totalmem(),
  },
  config: {
    scenario, memorySpec, memoryBytes, slots, localSlots, runs, rounds,
    seriesCount, simulations, evalRuns, sampleMs, durationSec, settleSec, lateJoinAt,
  },
  result: null,
};

const service = await serve(files, { attach: attachRelay });
try {
  await withChrome(values.chrome, async (devtools, browser) => {
    report.browser = browser.product;
    if (scenario === "capacity") report.result = await runCapacityScenario(devtools, service.origin);
    else if (scenario === "idle") report.result = await runIdleScenario(devtools, service.origin);
    else if (scenario === "fixture-matrix") report.result = await runFixtureMatrixScenario(devtools, service.origin);
    else if (scenario === "sync-scale") report.result = await runSyncScaleScenario(devtools, service.origin);
    else if (scenario === "train-worker") report.result = await runTrainWorkerScenario(devtools, service.origin);
  });
} finally {
  for (const socket of service.relay.clients) socket.terminate();
  service.relay.close();
  service.server.closeAllConnections();
  service.server.close();
}

if (values.output) {
  await writeFile(values.output, JSON.stringify(report, null, 2) + "\n");
}

console.log(JSON.stringify({
  scenario: report.config.scenario,
  memory: report.config.memorySpec,
  engineVersion: report.engineVersion,
  browser: report.browser,
  summary: report.result?.summary ?? report.result?.results?.map((r) => ({
    name: r.name,
    elapsedMs: Math.round(r.elapsedMs),
    failed: r.failed,
    peakLinearMiB: Math.max(...r.points.map((p) => p.wasm?.linearBytes ?? 0)) / (1024 * 1024),
  })) ?? report.result?.trials?.map((t) => ({
    totalResults: t.totalResults,
    catchupError: t.catchupError,
    firstMetaMs: t.receiverStatus?.firstMetaMs,
    syncCompleteMs: t.receiverStatus?.syncCompleteMs,
    senderPeakMiB: (t.senderAfter?.wasm?.linearBytes ?? 0) / (1024 * 1024),
    receiverPeakMiB: (t.receiverAfter?.wasm?.linearBytes ?? 0) / (1024 * 1024),
  })),
}, null, 2));
