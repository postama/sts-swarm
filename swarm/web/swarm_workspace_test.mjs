import assert from "node:assert/strict";
import { mkdir, writeFile } from "node:fs/promises";
import { join } from "node:path";
import { parseArgs } from "node:util";
import { attachRelay } from "../signaling/local.mjs";
import { launchCampaign, openAdmin, reports, selectExperiment, waitFor, withChrome } from "./chrome.mjs";
import { loadSwarmAssets, serve } from "./hosting.mjs";

const { values } = parseArgs({ options: { headless: { type: "boolean" }, "skip-build": { type: "boolean" }, chrome: { type: "string" } } });
if (!values.headless) throw new Error("Run with --headless");
const artifacts = process.env.SWARM_WORKSPACE_ARTIFACTS;
if (artifacts) await mkdir(artifacts, { recursive: true });

const files = await loadSwarmAssets(values["skip-build"]);
const { engine_version: engineVersion } = JSON.parse(files.get("/engine-version.json").raw);
const service = await serve(files, { attach: attachRelay });
try {
  await withChrome(values.chrome, async (devtools) => {
    const { tab: admin, workerUrl } = await openAdmin(devtools, service.origin, "workspace");
    const evaluate = (tab, code) => devtools.evaluate(tab.sessionId, code);
    const click = (tab, selector) => waitFor(() => evaluate(tab, `(() => {
      const element = document.querySelector(${JSON.stringify(selector)});
      if (!element || element.disabled) return false;
      element.click();
      return true;
    })()`), `enabled ${selector}`, 5000);
    const until = (tabs, description, test) => waitFor(async () => {
      const states = await reports(devtools, tabs);
      return test(states) && states;
    }, description, 45_000);
    async function enter(tab, selector) {
      await devtools.call("Page.bringToFront", {}, tab.sessionId);
      await devtools.call("Emulation.setFocusEmulationEnabled", { enabled: true }, tab.sessionId);
      await evaluate(tab, `document.querySelector(${JSON.stringify(selector)}).focus()`);
      assert.equal(await evaluate(tab, `document.activeElement.matches(${JSON.stringify(selector)})`), true);
      for (const type of ["keyDown", "keyUp"]) {
        await devtools.call("Input.dispatchKeyEvent", {
          type, key: " ", code: "Space", windowsVirtualKeyCode: 32,
        }, tab.sessionId);
      }
    }
    const media = (tab, theme) => devtools.call("Emulation.setEmulatedMedia", {
      features: [{ name: "prefers-color-scheme", value: theme }, { name: "prefers-reduced-motion", value: "reduce" }],
    }, tab.sessionId);
    async function viewport(tab, width, height, theme) {
      await devtools.call("Emulation.setDeviceMetricsOverride", {
        width, height, deviceScaleFactor: 1, mobile: width === 390,
      }, tab.sessionId);
      await media(tab, theme);
      await waitFor(() => evaluate(tab, `innerWidth === ${width} && document.documentElement.dataset.theme === "${theme}"`),
        `${width}px ${theme} layout`);
      assert.equal(await evaluate(tab, "document.documentElement.scrollWidth <= innerWidth"), true);
    }
    async function screenshot(tab, name) {
      if (!artifacts) return;
      const { data } = await devtools.call("Page.captureScreenshot", { format: "png" }, tab.sessionId);
      await writeFile(join(artifacts, `${name}.png`), Buffer.from(data, "base64"));
    }

    await click(admin, "#show-swarm");
    assert.equal(await evaluate(admin, `swarmStatus().workers === 0 && !!document.querySelector("#start-contributing:enabled")`), true);
    await click(admin, "#swarm-diagnostics summary");
    await waitFor(() => evaluate(admin, 'document.querySelector("#swarm-diagnostics").innerText.includes("0 active · 0 pending")'), "OTP queue readout");
    await click(admin, "#swarm-diagnostics summary");

    await devtools.call("Performance.enable", {}, admin.sessionId);
    async function cycleSwarm() {
      await click(admin, "#show-experiments");
      await click(admin, "#show-swarm");
      await click(admin, "#swarm-diagnostics summary");
    }
    for (let cycle = 0; cycle < 3; cycle++) await cycleSwarm();
    const idleResources = await resources();
    for (let cycle = 0; cycle < 12; cycle++) await cycleSwarm();
    console.log(JSON.stringify({ idleCycles: 12, adminAfterGc: { initial: idleResources, final: await resources() } }));
    await click(admin, "#swarm-diagnostics summary");

    const peers = [];
    const peerContexts = [];
    for (const slots of [1, 2]) {
      const { browserContextId } = await devtools.call("Target.createBrowserContext");
      peerContexts.push(browserContextId);
      const url = new URL(workerUrl);
      url.searchParams.set("workers", String(slots));
      peers.push(await devtools.open(url.href, undefined, { browserContextId, init: `
        const RealWorker = window.Worker;
        window.Worker = class extends RealWorker {
          constructor(url, options) {
            super(url, options);
            if (new URL(url, location.href).pathname === ${JSON.stringify(`/engine/${engineVersion}/out/worker.mjs`)}) window.testControlWorker = this;
          }
        };
      ` }));
      await until([admin], "advertised worker capacity", ([state]) => state.activeWorkers === (slots === 1 ? 1 : 3));
    }
    const tabs = [admin, ...peers];
    await until(tabs, "three peer sessions in the mesh", ([a, b, c]) =>
      a.connected === 2 && b.connected === 2 && c.connected === 2 && b.workers === 1 && c.workers === 2);
    assert.equal(await evaluate(admin, 'document.querySelectorAll(".device-node").length'), 3);
    assert.equal(await evaluate(peers[0], '!document.querySelector("#launch, #invite, #show-settings, #swarm-diagnostics")'), true);

    await evaluate(admin, `const input = document.querySelector("#worker-count");
      input.value = "1"; input.dispatchEvent(new Event("change", { bubbles: true }))`);
    await click(admin, "#start-contributing");
    await until(tabs, "local and remote capacity together", ([a]) =>
      a.workers === 1 && a.activeWorkers === 4 && new Set(a.compute.map(({ peerId }) => peerId)).size === 3);
    await click(admin, "#stop-contributing");
    await until(tabs, "control mode restored", ([a]) => !a.workers && a.activeWorkers === 3);

    // Hold real blob parts briefly so the OTP queue has observable active and pending work.
    for (const peer of peers) {
      await evaluate(peer, `(() => {
        const send = RTCDataChannel.prototype.send;
        const held = [];
        RTCDataChannel.prototype.send = function (message) {
          if (typeof message === "string" && JSON.parse(message).type === "blob_part") {
            held.push([this, message]);
          } else {
            send.call(this, message);
          }
        };
        window.releasePrefetchParts = () => {
          RTCDataChannel.prototype.send = send;
          for (const [channel, message] of held) {
            if (channel.readyState === "open") send.call(channel, message);
          }
        };
      })()`);
    }

    await click(admin, "#show-experiments");
    await launchCampaign(devtools, admin, 48, { evalRuns: 3 });
    await until([admin], "first live run and an active lease", ([state]) => state.leaseCount && state.simsPerSec > 0);
    await click(admin, "#show-swarm");
    await until([admin], "live history with multiple completed runs", ([a]) => a.results.length >= 5 && a.leaseCount > 0);
    let queue;
    await waitFor(async () => {
      await click(admin, "#swarm-diagnostics summary");
      queue = await waitFor(() => evaluate(admin, `document.querySelector("#swarm-diagnostics details").innerText
        .match(/([0-9]+) active · ([0-9]+) pending/)?.slice(1)`), "sampled local queue", 3000);
      await click(admin, "#swarm-diagnostics summary");
      return queue.every((count) => Number(count) > 0);
    }, "OTP-owned active and pending experience requests", 8000).catch((error) => {
      throw new Error(`${error.message} (last sample: ${queue?.join(", ")})`, { cause: error });
    });
    for (const peer of peers) await evaluate(peer, "window.releasePrefetchParts()");
    await evaluate(admin, 'window.scrollTo({ top: 0, behavior: "instant" })');
    await devtools.call("Performance.enable", {}, admin.sessionId);
    const before = await devtools.call("Performance.getMetrics", {}, admin.sessionId);
    await viewport(admin, 1440, 1000, "light");
    await screenshot(admin, "swarm-desktop-light");
    await viewport(admin, 768, 1024, "dark");
    await screenshot(admin, "swarm-tablet-dark");
    await viewport(admin, 390, 844, "dark");
    await screenshot(admin, "swarm-mobile-dark");
    await evaluate(admin, 'document.querySelector(".topology").scrollIntoView({ block: "start", behavior: "instant" })');
    await screenshot(admin, "swarm-mobile-network-dark");
    await evaluate(admin, 'window.scrollTo({ top: 0, behavior: "instant" })');
    await viewport(admin, 390, 640, "light");
    assert.equal(await evaluate(admin, 'document.querySelector("#start-contributing").getBoundingClientRect().bottom < innerHeight - 55'), true);
    await screenshot(admin, "swarm-mobile-short-light");
    await viewport(peers[1], 390, 844, "light");
    await screenshot(peers[1], "swarm-contributor-light");
    await viewport(peers[0], 900, 850, "dark");
    await screenshot(peers[0], "swarm-contributor-dark");
    const after = await devtools.call("Performance.getMetrics", {}, admin.sessionId);
    const metric = ({ metrics }, name) => metrics.find(({ name: key }) => key === name)?.value;
    console.log(JSON.stringify({
      rendererTaskMs: Math.round(1000 * (metric(after, "TaskDuration") - metric(before, "TaskDuration"))),
      sampleMs: Math.round(1000 * (metric(after, "Timestamp") - metric(before, "Timestamp"))),
    }));

    await viewport(admin, 1440, 1000, "light");
    await enter(admin, ".device-node:not(.observer)");
    await waitFor(() => evaluate(admin, '!!document.querySelector(".device-node[aria-pressed=true]")'), "keyboard selection", 5000);

    await enter(peers[0], "#enter-screensaver");
    await waitFor(() => evaluate(peers[0], 'document.fullscreenElement !== null && document.querySelector("#screensaver").open'), "fullscreen screensaver", 5000);
    await evaluate(peers[0], "document.exitFullscreen()");
    await waitFor(() => evaluate(peers[0], '!document.querySelector("#screensaver").open'), "screensaver exit", 5000);
    await click(peers[0], "#stop-contributing");
    await until(tabs, "paused capacity removed", ([a, b]) => a.activeWorkers === 2 && b.workers === 0);
    await click(peers[0], "#start-contributing");
    await until(tabs, "resumed capacity", ([a, b]) => a.activeWorkers === 3 && b.workers === 1);
    await evaluate(peers[0], `const input = document.querySelector("#worker-count");
      input.value = "3"; input.dispatchEvent(new Event("change", { bubbles: true }))`);
    await click(peers[0], 'button:not([id]):has(+ #stop-contributing)');
    await until(tabs, "slot restart", ([a, b]) => a.activeWorkers === 5 && b.workers === 3);

    await devtools.close(peers[0]);
    await until([admin], "disconnected capacity removed", ([a]) => a.activeWorkers === 2 && a.connected === 1);
    await waitFor(() => evaluate(admin, 'document.querySelectorAll(".device-node").length === 2'), "disconnected node removed");
    const { browserContextId } = await devtools.call("Target.createBrowserContext");
    const late = await devtools.open(`${service.origin}/?room=workspace&admin=${await evaluate(admin, "swarmStatus().publicKey")}`,
      undefined, { browserContextId });
    await until([late], "late browser gets metadata while compute remains off", ([a]) => !a.workers && a.results.length > 0);
    const [lateStatus, contributor] = await reports(devtools, [late, peers[1]]);
    const result = lateStatus.results.find(({ peer_id }) => peer_id === contributor.peerId);
    assert(result, "Late observer has a result from the remaining contributor");
    const seed = lateStatus.manifest.start_seed + result.chunk_index;
    await evaluate(late, `(() => {
      const send = RTCDataChannel.prototype.send;
      const put = IDBObjectStore.prototype.put;
      const post = Worker.prototype.postMessage;
      const now = () => performance.now();
      const timings = window.retrievalTiming = {};
      RTCDataChannel.prototype.send = function (message) {
        const request = typeof message === "string" && JSON.parse(message);
        if (request?.type === "blob_request" && request.digest === ${JSON.stringify(result.digest)}) {
          (timings.requests ??= []).push(now());
        }
        return send.call(this, message);
      };
      IDBObjectStore.prototype.put = function (record) {
        if (this.name === "experience" && record.key.at(-1) === ${JSON.stringify(result.digest)}) {
          timings.write = now();
          this.transaction.addEventListener("complete", () => { timings.committed = now(); }, { once: true });
        }
        return put.call(this, record);
      };
      Worker.prototype.postMessage = function (message, ...args) {
        if (message?.mode === "playback") timings.reconstruction = now();
        return post.call(this, message, ...args);
      };
    })()`);
    for (const sender of [admin, peers[1]]) {
      await evaluate(sender, `(() => {
        const send = RTCDataChannel.prototype.send;
        const held = [];
        RTCDataChannel.prototype.send = function (message) {
          const part = typeof message === "string" && JSON.parse(message);
          if (part?.type === "blob_part" && part.digest === ${JSON.stringify(result.digest)}) {
            held.push([this, message]);
            return;
          }
          send.call(this, message);
        };
        window.releaseRecording = () => {
          RTCDataChannel.prototype.send = send;
          for (const [channel, message] of held.splice(0)) {
            if (channel.readyState === "open") send.call(channel, message);
          }
        };
      })()`);
    }
    await waitFor(() => evaluate(late, selectExperiment(lateStatus.manifest.id)),
      "late observer can select the synchronized experiment");
    const replay = `button[aria-label="Replay seed ${seed}"]`;
    await devtools.call("Page.bringToFront", {}, late.sessionId);
    await viewport(late, 1440, 1000, "light");
    await click(late, replay);
    const stage = '[data-retrieval-stage="requesting"]';
    await waitFor(() => evaluate(late, `!!document.querySelector(${JSON.stringify(stage)})`), "slow recording request");
    await screenshot(late, "retrieval-slow-desktop-light");
    await waitFor(() => evaluate(late, `document.querySelector(${JSON.stringify(stage)})?.textContent.match(/Attempt [2-9]/)`),
      "OTP issues a new request after the stalled transfer", 6000);
    await screenshot(late, "retrieval-recovery-desktop-light");
    for (const [width, height, theme] of [[1440, 1000, "dark"], [768, 900, "dark"], [390, 844, "dark"], [390, 620, "light"]]) {
      await viewport(late, width, height, theme);
      assert(await evaluate(late, `(() => {
        const dialog = document.querySelector("#run-inspector");
        return dialog.scrollWidth <= innerWidth && dialog.querySelector(".actions button").getBoundingClientRect().bottom <= innerHeight;
      })()`));
      await screenshot(late, `retrieval-recovery-${width}x${height}-${theme}`);
    }

    await click(late, "#run-inspector .actions button");
    assert(!await evaluate(late, '!!document.querySelector("#run-inspector")'));
    await click(late, replay);
    await waitFor(() => evaluate(late, `!!document.querySelector(${JSON.stringify(stage)})`), "reopened request shares the in-flight recording");
    const started = await evaluate(late, "performance.now()");
    for (const sender of [admin, peers[1]]) await evaluate(sender, "window.releaseRecording()");
    const verified = () => evaluate(late, '!!document.querySelector("#inspector-verification")');
    await waitFor(verified, "late observer reconstructs a remote recording");
    const ready = await evaluate(late, "performance.now()");
    const timing = await evaluate(late, "window.retrievalTiming");
    assert(timing.requests.length >= 2 && timing.write >= started &&
      timing.committed >= timing.write && timing.reconstruction >= timing.committed);
    await click(late, "#run-inspector .back");
    const startCached = await evaluate(late, "performance.now()");
    await click(late, replay);
    await waitFor(verified, "late observer reopens a cached recording");
    const cachedOpenMs = await evaluate(late, "performance.now()") - startCached;
    assert.equal(await evaluate(late, "window.retrievalTiming.requests.length"), timing.requests.length);
    console.log(JSON.stringify({ firstRequestToReleaseMs: started - timing.requests[0],
      releaseToWriteMs: timing.write - started, writeToCommitMs: timing.committed - timing.write,
      commitToWorkerMs: timing.reconstruction - timing.committed, workerToReadyMs: ready - timing.reconstruction,
      cachedOpenMs, timingScope: "Controlled response hold and UI readiness with polling" }));
    await click(late, "#run-inspector .back");

    const quotaResult = (await reports(devtools, [late]))[0].results
      .find((record) => record.peer_id === contributor.peerId && record.digest !== result.digest);
    assert(quotaResult, "A second contributor recording is available for the storage fixture");
    await evaluate(late, `(() => {
      const put = IDBObjectStore.prototype.put;
      IDBObjectStore.prototype.put = function (record) {
        if (this.name === "experience" && record.key.at(-1) === ${JSON.stringify(quotaResult.digest)}) {
          IDBObjectStore.prototype.put = put;
          throw new DOMException("Injected quota failure", "QuotaExceededError");
        }
        return put.call(this, record);
      };
    })()`);
    await click(late, `button[aria-label="Replay seed ${lateStatus.manifest.start_seed + quotaResult.chunk_index}"]`);
    await waitFor(() => evaluate(late, 'document.querySelector("#run-inspector [role=alert]")?.textContent.includes("Browser storage is full")'),
      "verified recording reports injected quota failure");
    await click(late, "#run-inspector .waiting button");
    await waitFor(verified, "retry recovers after the injected storage failure");
    await click(late, "#run-inspector .back");

    // Repeat monitored view lifecycles with the same loaded metadata and no new replay work.
    async function resources() {
      await devtools.call("HeapProfiler.collectGarbage", {}, admin.sessionId);
      const { documents, nodes, jsEventListeners } = await devtools.call("Memory.getDOMCounters", {}, admin.sessionId);
      const { metrics } = await devtools.call("Performance.getMetrics", {}, admin.sessionId);
      return { documents, nodes, jsEventListeners, jsHeapBytes: metrics.find(({ name }) => name === "JSHeapUsedSize").value };
    }
    const initial = await resources();
    for (let cycle = 0; cycle < 12; cycle++) {
      await click(admin, "#show-swarm");
      await click(admin, "#swarm-diagnostics summary");
      await click(admin, "#show-experiments");
      await click(late, replay);
      await waitFor(verified, "repeated cached reconstruction");
      await click(late, "#run-inspector .back");
    }
    assert.equal(await evaluate(late, "window.retrievalTiming.requests.length"), timing.requests.length);
    assert.equal(await evaluate(admin, 'performance.getEntriesByType("resource").some(({ name }) => new URL(name).pathname.startsWith("/engine/") && new URL(name).pathname.endsWith("/replay.mjs"))'), false);
    console.log(JSON.stringify({ cycles: 12, adminAfterGc: { initial, final: await resources() } }));
    const contributorTab = peers[1];
    assert(await evaluate(contributorTab, '!!window.testControlWorker'));
    await evaluate(contributorTab, 'testControlWorker.dispatchEvent(new ErrorEvent("error", { message: "Injected control VM exit" }))');
    await waitFor(() => evaluate(contributorTab, `(async () => {
      const state = await swarmStatus();
      return state.controlFailed && !state.joined && !state.connected && !state.workers && !state.otpReady &&
        state.controlFailure.includes("Injected control VM exit") &&
        [...document.querySelectorAll("button")].some((button) => button.textContent === "Reload swarm");
    })()`), "control VM loss clears stale contributor capacity and offers recovery", 8000);
    await evaluate(contributorTab, '[...document.querySelectorAll("button")].find((button) => button.textContent === "Reload swarm").click()').catch(() => {});
    await waitFor(() => evaluate(contributorTab, `(async () => {
      const state = await window.swarmStatus?.();
      return state?.otpReady && state.joined && state.workers === 2;
    })()`).catch(() => false), "contributor reconnects after reload", 45_000);
    const firstUrl = new URL(workerUrl);
    firstUrl.searchParams.set("workers", "1");
    const recovered = await devtools.open(firstUrl.href, undefined, { browserContextId: peerContexts[0] });
    await until([admin, recovered, contributorTab], "both contributors rejoin with the original caches", ([a, b, c]) =>
      a.connected >= 2 && a.activeWorkers === 3 && b.workers === 1 && c.workers === 2);
    await waitFor(async () => {
      const [state] = await reports(devtools, [admin]);
      const trained = state.experiments.some((entry) => entry.manifest.phase === "train" && entry.training);
      const evaluated = state.experiments.some((entry) => entry.manifest.phase === "eval" && entry.results.length === 3);
      return trained && evaluated;
    }, "genuine learning and held-out evaluation finish with the remote swarm", 90_000);
    console.log("Workspace verified with two isolated contributors, live campaign activity, and a late observer.");
  });
} finally {
  for (const socket of service.relay.clients) socket.terminate();
  service.relay.close();
  service.server.closeAllConnections();
  service.server.close();
}
