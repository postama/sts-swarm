import { otpControlVm } from "./otp_bridge.mjs";
import assert from "node:assert/strict";
import { mkdtemp, readFile, rm } from "node:fs/promises";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { setTimeout as delay } from "node:timers/promises";
import { parseArgs } from "node:util";
import { attachRelay } from "../signaling/local.mjs";
import { convergenceData, shortExperiment } from "../ui/src/metrics.js";
import { launchCampaign, mountAlternateEngine, reports, selectExperiment, waitFor, withChrome } from "./chrome.mjs";
import { loadSwarmAssets, serve } from "./hosting.mjs";
import { signAdmin } from "./protocol.mjs";

const { values: options } = parseArgs({
  options: {
    headless: { type: "boolean" },
    "skip-build": { type: "boolean" },
    chrome: { type: "string" },
  },
});
if (!options.headless) throw new Error("Run with --headless");

function instrumentControl() {
  window.workerBoots = 0;
  window.controlWorkerUrls = JSON.parse(sessionStorage.getItem("spire-control-worker-urls") ?? "[]");
  Object.defineProperty(navigator, "clipboard", {
    value: { writeText: async (value) => { window.copiedText = value; } },
  });
  window.Worker = class extends window.Worker {
    constructor(...args) {
      const target = String(args[0]);
      if (target.endsWith("/out/worker.mjs")) {
        window.controlWorkerUrls.push(new URL(target, location.href).pathname);
        sessionStorage.setItem("spire-control-worker-urls", JSON.stringify(window.controlWorkerUrls));
      }
      if (!target.endsWith("/train_worker.mjs") && !target.endsWith("/out/worker.mjs")) {
        window.workerBoots++;
        if (!window.allowReplayWorker) throw new Error("The phone control plane attempted to boot a compute worker");
      }
      super(...args);
    }
  };
  const send = RTCDataChannel.prototype.send;
  window.signedCommands = [];
  RTCDataChannel.prototype.send = function (text) {
    const message = JSON.parse(text);
    if (message.signature) window.signedCommands.push(message);
    return send.call(this, text);
  };
  const fillText = CanvasRenderingContext2D.prototype.fillText;
  window.chartText = new WeakMap();
  window.chartInk = new WeakMap();
  CanvasRenderingContext2D.prototype.fillText = function (text, ...args) {
    window.chartInk.set(this.canvas, this.fillStyle);
    if (!window.chartText.has(this.canvas)) window.chartText.set(this.canvas, new Set());
    window.chartText.get(this.canvas).add(String(text));
    return fillText.call(this, text, ...args);
  };
}

async function holdLearnedChunk() {
  const { TacticalExperience } = await import("/tactical_experience.mjs");
  const run = TacticalExperience.prototype.run;
  const held = Promise.withResolvers();
  window.releaseLearnedChunk = held.resolve;
  TacticalExperience.prototype.run = async function (...args) {
    window.learnedChunkHeld = true;
    await held.promise;
    return run.apply(this, args);
  };
  window.resumeLeaseTimer = async () => {
    const now = Date.now;
    const future = now() + swarmStatus().protocol.maxLeaseMs + 1;
    Date.now = () => future;
    try {
      const expired = swarmStatus().leases.length === 0;
      await window.swarmRenewLeases(future);
      // Allow the Popcorn scheduler_broadcast event to flush to the page.
      await new Promise((resolve) => setTimeout(resolve, 50));
      const { leases, claimsIssued } = swarmStatus();
      return { expired, renewed: leases.length === 1, claimsIssued };
    } finally {
      Date.now = now;
    }
  };
}

async function instrumentWorker() {
  const { TacticalExperience } = await import("/tactical_experience.mjs");
  const run = TacticalExperience.prototype.run;
  const { promise, resolve } = Promise.withResolvers();
  window.releaseChunks = resolve;

  // Preserve actual BEAM execution and leave time for mid-run commands on fast hosts.
  TacticalExperience.prototype.run = async function (...args) {
    await promise;
    const result = await run.call(this, ...args);
    await new Promise((resolve) => setTimeout(resolve, 350));
    return result;
  };
  const send = RTCDataChannel.prototype.send;
  const channels = new Set();
  RTCDataChannel.prototype.send = function (text) {
    channels.add(this);
    return send.call(this, text);
  };
  window.sendAsWorker = (message) => {
    for (const channel of channels) {
      if (channel.readyState === "open") send.call(channel, JSON.stringify(message));
    }
  };
}

async function wrongKeyAdminMessage(type, body, room) {
  const keys = await crypto.subtle.generateKey("Ed25519", false, ["sign", "verify"]);
  return signAdmin(otpControlVm, type, body, room, keys.privateKey);
}

async function cacheRecords(version, records) {
  const db = await new Promise((resolve, reject) => {
    const request = indexedDB.open("spire-swarm", version);
    request.onupgradeneeded = () => {
      const storeNames = version >= 4 ? ["tier1", "experience", "final_panels"] : ["tier1", "experience"];
      for (const name of storeNames) {
        if (request.result.objectStoreNames.contains(name)) continue;
        const store = request.result.createObjectStore(name, { keyPath: "key" });
        store.createIndex("scope", "scope");
      }
    };
    request.onerror = () => reject(request.error);
    request.onsuccess = () => resolve(request.result);
  });
  try {
    const transaction = db.transaction(["tier1", "experience"], records.length ? "readwrite" : "readonly");
    const done = new Promise((resolve, reject) => {
      transaction.oncomplete = resolve;
      transaction.onabort = () => reject(transaction.error);
    });
    const requests = [...transaction.objectStoreNames].map((name) => {
      const store = transaction.objectStore(name);
      for (const record of records) store.put(record);
      return store.getAllKeys();
    });
    await done;
    return requests.map(({ result }) => result);
  } finally {
    db.close();
  }
}

async function exercise(devtools, browser, origin, engineVersion, downloadPath, files) {
  const evaluate = (tab, script) => devtools.evaluate(tab.sessionId, script);
  const cacheKeys = (tab, version = 5, scopes = []) =>
    evaluate(tab, `(${cacheRecords.toString()})(${version}, ${JSON.stringify(
      scopes.map((scope) => ({ scope, key: [...scope, "test-record"] })),
    )})`);
  const click = (tab, id) => waitFor(() => evaluate(tab, `(() => {
    const button = document.getElementById(${JSON.stringify(id)});
    if (!button || button.disabled) return false;
    button.click();
    return true;
  })()`), `#${id} is ready`);
  const seriesAction = (tab, id, action) => waitFor(() => evaluate(tab, `(() => {
    const button = document.querySelector('[data-experiment-series="${id}"] [data-series-action="${action}"]:enabled');
    button?.click();
    return Boolean(button);
  })()`), `series action ${action} is ready`);
  const selectOption = (tab, id, value) => evaluate(tab, `(() => {
    const select = document.getElementById(${JSON.stringify(id)});
    select.value = ${JSON.stringify(value)};
    select.dispatchEvent(new Event("change", { bubbles: true }));
  })()`);
  const chartText = (tab, label, text) => waitFor(() => evaluate(tab, `(() => {
    const canvas = document.querySelector('canvas[aria-label="${label}"]');
    return window.chartText.get(canvas)?.has(${JSON.stringify(text)});
  })()`), `"${label}" draws "${text}"`);
  const until = (tabs, label, predicate) => waitFor(async () => {
    const state = await reports(devtools, tabs);
    return predicate(state) ? state : null;
  }, label, 45_000);
  const mobile = { init: `(${instrumentControl.toString()})()`, mobile: true };
  const { browserContextId: workerContextId } = await devtools.call("Target.createBrowserContext");
  const unpinned = await devtools.open(`${origin}/swarm.html`, undefined, {
    init: `(${instrumentControl.toString()})()`, browserContextId: workerContextId,
  });
  await waitFor(() => evaluate(unpinned, 'document.querySelector("#status").textContent === "Open a worker invite to connect to the swarm."'),
    "a fresh worker requires a trusted pin");
  assert.equal(await evaluate(unpinned, "window.workerBoots"), 0);
  assert.equal(await evaluate(unpinned, "window.swarmStatus().then(({ joined }) => joined)"), false);
  const legacyScope = ["legacy-room", "legacy-pin"];
  assert.deepEqual(await cacheKeys(unpinned, 2, [legacyScope]), [
    [[...legacyScope, "test-record"]], [[...legacyScope, "test-record"]],
  ]);
  await devtools.close(unpinned);

  const desktop = await devtools.open(`${origin}/?room=desktop-layout`, undefined, { init: mobile.init });
  await devtools.call("Emulation.setDeviceMetricsOverride", {
    width: 1440, height: 900, deviceScaleFactor: 1, mobile: false,
  }, desktop.sessionId);
  await until([desktop], "desktop control connects", ([view]) => view.joined);
  await waitFor(() => evaluate(desktop, `(() => {
    const status = document.querySelector(".connection-status");
    const nav = document.querySelector("nav[aria-label=Primary]");
    return innerWidth === 1440 && innerHeight === 900 && document.documentElement.scrollWidth === innerWidth &&
      status.checkVisibility() && /Connected · no compute.*0 other peers · 0 slots/s.test(status.textContent) &&
      [...nav.querySelectorAll("button")].map((button) => button.textContent.trim()).join(",") === "Experiments,Insights,Swarm" &&
      nav.getBoundingClientRect().top < 30 &&
      !document.querySelector("#export-comparison, #chart-ascension, #chart-source");
  })()`), "desktop header shows all destinations and joined status", 10_000);
  await click(desktop, "new-experiment");
  await devtools.call("Input.dispatchMouseEvent", { type: "mousePressed", x: 10, y: 10, button: "left", clickCount: 1 }, desktop.sessionId);
  await devtools.call("Input.dispatchMouseEvent", { type: "mouseReleased", x: 10, y: 10, button: "left", clickCount: 1 }, desktop.sessionId);
  assert.equal(await evaluate(desktop, `!document.querySelector("dialog[open]") && workerBoots === 0 &&
    swarmStatus().otpReady === true &&
    performance.getEntriesByType("resource").every(({ name }) => !new URL(name).pathname.includes("/rust_wasm/"))`), true);
  await click(desktop, "show-settings");
  await selectOption(desktop, "appearance", "dark");
  await evaluate(desktop, "window.beforeThemeReload = true");
  await devtools.call("Page.reload", {}, desktop.sessionId);
  await waitFor(() => evaluate(desktop, '!window.beforeThemeReload && typeof swarmStatus === "function"'), "reloaded theme document");
  await until([desktop], "desktop control reconnects after reload", ([view]) => view.joined);
  assert.equal(await evaluate(desktop, 'document.documentElement.dataset.theme'), "dark");
  await click(desktop, "show-settings");
  assert.equal(await evaluate(desktop, 'document.querySelector("#appearance").value'), "dark");
  await selectOption(desktop, "appearance", "system");
  await devtools.close(desktop);

  const main = await devtools.open(origin, undefined, mobile);
  await until([main], "main connects and loads signing authority on page load",
    ([view]) => view.joined && view.canSign && view.engineVersion && view.room === "main");
  assert.equal(await evaluate(main, 'document.querySelector("#room")'), null);
  await click(main, "new-experiment");
  assert.equal(await evaluate(main, 'document.querySelector("#launch").disabled'), false);
  assert.equal(await evaluate(main, `(() => {
    const dialog = document.querySelector("dialog[open]");
    const fields = dialog.querySelector(".launch-fields");
    const header = dialog.querySelector(".launch-header");
    const launch = dialog.querySelector("#launch");
    const advanced = dialog.querySelector("details");
    if (advanced.open) return false;
    advanced.open = true;
    const top = header.getBoundingClientRect().top;
    const bottom = launch.getBoundingClientRect().bottom;
    fields.scrollTop = fields.scrollHeight;
    const usable = innerWidth === 390 && innerHeight === 844 && document.documentElement.scrollWidth === innerWidth &&
      dialog.getBoundingClientRect().width <= innerWidth && dialog.scrollWidth === dialog.clientWidth &&
      fields.scrollTop > 0 && header.getBoundingClientRect().top === top &&
      launch.getBoundingClientRect().bottom === bottom && bottom <= innerHeight &&
      launch.getBoundingClientRect().height >= 44 && getComputedStyle(document.querySelector("#runs")).fontSize === "16px";
    advanced.open = false;
    return usable;
  })()`), true);
  assert.deepEqual(await evaluate(main, `[
    document.querySelector("#new-title").textContent,
    document.querySelector("#runs").valueAsNumber,
    document.querySelector("#simulations").valueAsNumber,
    document.querySelector("#self-play-workload") === null,
    document.querySelector('input[name="launch_mode"]:checked').value,
    document.querySelector("#starting") === null,
    document.getElementById("init-seed").valueAsNumber,
  ]`), ["New experiment", 8, 4, true, "fresh", true, 101]);
  assert.deepEqual(await evaluate(main, `["ascension", "width", "layers", "heads", "learning-rate", "eval-runs", "eval-start-seed"]
    .map(id => document.getElementById(id).valueAsNumber)`), [0, 16, 1, 2, 0.003, 8, 1_000_000]);
  assert.equal(await evaluate(main, 'document.querySelector("#experiment-label").maxLength'), 48);
  await evaluate(main, `(() => {
    const rounds = document.getElementById("rounds");
    rounds.value = 2;
    rounds.dispatchEvent(new Event("input", { bubbles: true }));
  })()`);
  assert.match(await evaluate(main, 'document.querySelector(".launch-workload").textContent'), /32 total runs.*16 training \+ 16 evaluation/s);
  await evaluate(main, `(() => {
    const rounds = document.getElementById("rounds");
    rounds.value = 3;
    rounds.dispatchEvent(new Event("input", { bubbles: true }));
  })()`);
  await devtools.call("Emulation.setDeviceMetricsOverride", {
    width: 390, height: 480, deviceScaleFactor: 3, mobile: true,
  }, main.sessionId);
  await waitFor(() => evaluate(main, `innerHeight === 480 &&
    document.getElementById("launch").getBoundingClientRect().bottom <= innerHeight &&
    document.querySelector(".launch-fields").scrollHeight > document.querySelector(".launch-fields").clientHeight`),
  "launch stays usable in a shortened mobile viewport");
  await devtools.setMobileViewport(main, true);
  await evaluate(main, 'document.querySelector("#heads").value = 3; document.querySelector("#heads").dispatchEvent(new Event("input", { bubbles: true }))');
  await click(main, "launch");
  assert.match(await evaluate(main, 'document.querySelector("#experiment [role=alert]").textContent'), /Heads must divide Width/);
  assert.equal(await evaluate(main, 'document.querySelector("#experiment details").open && document.activeElement.id === "heads"'), true);
  await evaluate(main, `
    for (const [id, value] of [["heads", 2], ["eval-start-seed", 124]]) {
      const input = document.getElementById(id);
      input.value = value;
      input.dispatchEvent(new Event("input", { bubbles: true }));
    }
  `);
  await click(main, "launch");
  await waitFor(() => evaluate(main, 'document.querySelector("#experiment [role=alert]")?.textContent.includes("outside the training range")'), "OTP rejects overlapping held-out seeds");
  assert.match(await evaluate(main, 'document.querySelector("#experiment [role=alert]").textContent'), /outside the training range \(101–124\)/);
  assert.equal(await evaluate(main, 'window.swarmStatus().experiments.length'), 0);
  await evaluate(main, `for (const [id, value] of Object.entries({
    runs: 2, rounds: 1, simulations: 1, ascension: 1, "eval-runs": 0, width: 8, heads: 1,
  })) document.getElementById(id).value = value`);
  await click(main, "launch");
  const [launched] = await until([main], "signed campaign launch", ([view]) => view.manifest);
  assert.equal(launched.manifest.ascension, 1);
  await waitFor(() => evaluate(main, `document.querySelector(".activity .badge")?.textContent === "Queued" &&
    document.querySelector(".activity").textContent.includes("Waiting for a compatible worker") &&
    !document.querySelector("#progress-title") && swarmStatus().workers === 0`), "launch queues without turning on local compute");
  await seriesAction(main, launched.manifest.series_id, "pause");
  await until([main], "signed pause saved", ([view]) => !view.busy && view.lifecycle.status === "paused");
  await seriesAction(main, launched.manifest.series_id, "resume");
  await until([main], "signed resume saved", ([view]) => !view.busy && view.lifecycle.revision === 2);
  await click(main, "show-swarm");
  await click(main, "invite");
  const defaultInvite = new URL(await waitFor(() => evaluate(main, "window.copiedText"), "signed invite copied"));
  assert.equal(defaultInvite.searchParams.get("room"), "main");
  const workerBrowser = { browserContextId: workerContextId };
  const workerUrl = new URL(defaultInvite);
  workerUrl.searchParams.set("workers", "2");
  const invited = await devtools.open(workerUrl.href, undefined, workerBrowser);
  await until([invited], "the invite auto-connects the worker",
    ([view]) => view.joined && view.room === "main" && view.connected === 1);
  assert.equal(await evaluate(invited, `!!document.querySelector("#contributor-view") &&
    !document.querySelector("#show-experiments, #show-insights, #show-swarm, #show-settings")`), true);
  assert.ok((await cacheKeys(invited)).flat().every(([room]) => room !== legacyScope[0]),
    "Opening v3 drops records from both legacy stores");
  assert.equal(await evaluate(invited, 'Object.keys(localStorage).some((key) => key.startsWith("spire-admin:"))'), false);
  const [finished] = await until([main], "the campaign round completes and trains",
    ([view]) => view.results.length === 2 && view.experiments[0]?.training);
  await devtools.close(invited);
  const cached = await devtools.open(`${origin}/swarm.html`, undefined, workerBrowser);
  await until([cached], "the worker uses its saved public pin on a bare URL",
    ([view]) => view.joined && view.room === "main" && view.connected === 1);
  await devtools.close(cached);
  await devtools.call("Target.disposeBrowserContext", { browserContextId: workerContextId });
  const oldEngine = "0".repeat(64);
  const oldScope = ["main", finished.publicKey, oldEngine];
  const otherScopes = [["main", "f".repeat(64), oldEngine], ["other-room", finished.publicKey, oldEngine]];
  await cacheKeys(main, 5, [oldScope, ...otherScopes]);
  await devtools.close(main);

  const recoveryUrl = new URL(defaultInvite);
  recoveryUrl.searchParams.delete("mode");
  const recovered = await devtools.open(recoveryUrl.href, undefined, mobile);
  const [local] = await until([recovered], "a new tab restores both chunks from IndexedDB",
    ([view]) => view.joined && !view.connected && view.locallyRecoveredChunks.length === 2);
  assert.equal(local.results.length, 2);
  assert.deepEqual(local.manifest, finished.manifest);
  assert.deepEqual(local.lifecycle, finished.lifecycle);
  assert.ok(local.manifest.signature && local.lifecycle.signature);
  const ordered = (results) => results.toSorted((a, b) => a.chunk_index - b.chunk_index);
  assert.deepEqual(ordered(local.results), ordered(finished.results));
  for (const keys of await cacheKeys(recovered)) {
    assert.deepEqual(keys.filter((key) => key[2] === oldEngine),
      otherScopes.map((scope) => [...scope, "test-record"]), "Startup prunes only the old engine in this room and pin");
  }
  await waitFor(() => evaluate(recovered, 'document.querySelector("#chart-ascension")?.value === "1" && ' +
    'Boolean(document.querySelector("[data-experiment-series]"))'), "the restored campaign series renders at Ascension 1");
  await click(recovered, "comparison-title");
  await click(recovered, "copy-comparison");
  const comparison = await evaluate(recovered, "window.copiedText");
  assert.match(comparison, /Full-Run Self-Play · Ascension 1/);
  assert.ok(comparison.includes(local.manifest.series_id));
  await devtools.call("Browser.setDownloadBehavior", { behavior: "allow", downloadPath });
  await click(recovered, "export-comparison");
  const table = await waitFor(async () => {
    try {
      return JSON.parse(await readFile(join(downloadPath, "campaign_self_play-a1-comparison.json"), "utf8"));
    } catch (error) {
      if (error.code !== "ENOENT") throw error;
    }
  }, "the browser downloads the filtered comparison JSON");
  assert.deepEqual([table.workload, table.ascension, table.rows.length], ["campaign_self_play", 1, 1]);
  assert.deepEqual([table.rows[0].seriesId, table.rows[0].runsCompleted, table.rows[0].status],
    [local.manifest.series_id, 2, "Complete"]);
  await evaluate(recovered, 'document.querySelector("[data-series] button").click()');
  assert.ok(await evaluate(recovered, 'Boolean(document.querySelector("#copy-summary"))'));
  await evaluate(recovered, '[...document.querySelectorAll("button")].find(button => button.textContent.includes("All experiments")).click()');
  assert.equal(await evaluate(recovered, 'document.querySelector("#chart-workload") === null'), true);
  assert.deepEqual(await evaluate(recovered, '[...document.querySelector("#chart-metric").options].map(({text}) => text)'),
    ["Mean Floors", "Act II %", "Act III %", "Win %", "Mean Combat HP", "Mean Deck Size", "Strategic loss", "Tactical loss"]);
  assert.equal(await evaluate(recovered, 'document.querySelector("#chart-metric").value'), "total_floors");

  const { browserContextId: syncContextId } = await devtools.call("Target.createBrowserContext");
  const older = await devtools.open(recoveryUrl.href, undefined, {
    ...mobile, browserContextId: syncContextId,
    init: `${mobile.init}; (() => {
      const fetch = window.fetch;
      window.fetch = async (url, options) => {
        const response = await fetch(url, options);
        if (url !== "/engine-version.json") return response;
        const reference = await response.json();
        reference.engine_version = ${JSON.stringify(oldEngine)};
        return Response.json(reference);
      };
    })()`,
  });
  const [current, incompatible] = await until([recovered, older], "different-engine tabs reject the handshake",
    ([a, b]) => b.joined && (a.engineMismatch || b.engineMismatch));
  assert.equal(current.connected, 0);
  assert.equal(incompatible.connected, 0);
  assert.deepEqual(incompatible.experiments, []);
  await waitFor(() => evaluate(current.engineMismatch ? recovered : older,
    '[...document.querySelectorAll("#engine-mismatch button")].some(button => button.textContent === "Reload")'),
    "the engine mismatch notice renders");
  await devtools.close(older);
  const freshPeer = await devtools.open(recoveryUrl.href, undefined, { ...mobile, browserContextId: syncContextId });
  const [sender, recipient] = await until([recovered, freshPeer], "the cached replica syncs to an empty browser context",
    ([a, b]) => a.connected === 1 && b.connected === 1 && b.results.length === 2);
  assert.ok(sender.sync.sentManifests >= 1 && sender.sync.sentResults >= 2);
  assert.deepEqual(recipient.manifest, local.manifest);
  assert.deepEqual(recipient.lifecycle, local.lifecycle);
  assert.deepEqual(ordered(recipient.results), ordered(local.results));
  assert.deepEqual(recipient.locallyRecoveredChunks, []);
  assert.equal(recipient.locallyExecuted, 0);
  await devtools.call("Target.disposeBrowserContext", { browserContextId: syncContextId });

  const engineUpdateTab = async (contextId, attempted) => devtools.open(recoveryUrl.href, undefined, {
    ...mobile, browserContextId: contextId,
    init: `${mobile.init}; (() => {
      const key = "spire-engine-update-test-reads";
      if (${attempted}) sessionStorage.setItem("spire-engine-update-attempt", JSON.stringify({
        from: ${JSON.stringify(oldEngine)}, to: ${JSON.stringify(engineVersion)},
      }));
      const controlVmUrls = JSON.parse(sessionStorage.getItem("spire-control-vm-urls") ?? "[]");
      new PerformanceObserver((list) => {
        for (const entry of list.getEntries()) {
          const path = new URL(entry.name).pathname;
          if (path.endsWith("/control_vm.mjs")) controlVmUrls.push(path);
        }
        sessionStorage.setItem("spire-control-vm-urls", JSON.stringify(controlVmUrls));
      }).observe({ type: "resource", buffered: true });
      const fetch = window.fetch;
      window.fetch = async (url, options) => {
        const response = await fetch(url, options);
        if (url !== "/engine-version.json") return response;
        const reads = Number(sessionStorage.getItem(key) ?? 0);
        sessionStorage.setItem(key, String(reads + 1));
        if (reads !== 0) return response;
        const reference = await response.json();
        reference.engine_version = ${JSON.stringify(oldEngine)};
        return Response.json(reference);
      };
    })()`,
  });
  const { browserContextId: blockedContextId } = await devtools.call("Target.createBrowserContext");
  const blocked = await engineUpdateTab(blockedContextId, true);
  const [, blockedState] = await until([recovered, blocked], "OTP blocks a repeated engine reload",
    ([, view]) => view.engineUpdate.status === "reload_blocked");
  assert.equal(blockedState.engineVersion, oldEngine);
  assert.equal(await evaluate(blocked, 'sessionStorage.getItem("spire-engine-update-attempt") !== null'), true);
  assert.equal(await evaluate(blocked, 'sessionStorage.getItem("spire-engine-update-test-reads")'), "2",
    "the blocked tab reads boot metadata and checks the update once without reloading");
  await waitFor(() => evaluate(blocked,
    '[...document.querySelectorAll("[role=status]")].some(node => node.textContent.includes("Reload manually to retry"))'),
  "the manual engine reload banner renders");
  await devtools.close(blocked);
  await devtools.call("Target.disposeBrowserContext", { browserContextId: blockedContextId });

  const { browserContextId: reloadContextId } = await devtools.call("Target.createBrowserContext");
  const cookedManifestPath = `/engine/${engineVersion}/out/otp/manifest.json`;
  const cookedManifestAsset = files.get(cookedManifestPath);
  const cookedManifest = JSON.parse(cookedManifestAsset.raw);
  const [bundleName, bundle] = Object.entries(cookedManifest.bundles)[0];
  const bundlePath = `/engine/${engineVersion}/out/otp/${bundle.tar}`;
  const retiredTar = bundle.tar.replace(/\.tar$/, "-retired.tar");
  const retiredPath = `/engine/${engineVersion}/out/otp/${retiredTar}`;
  const retiredManifest = structuredClone(cookedManifest);
  retiredManifest.bundles[bundleName].tar = retiredTar;
  files.set(retiredPath, { ...files.get(bundlePath), raw: Buffer.from(files.get(bundlePath).raw) });
  files.set(cookedManifestPath, { ...cookedManifestAsset, raw: Buffer.from(JSON.stringify(retiredManifest)) });
  const warmTab = await devtools.open(recoveryUrl.href, undefined, { browserContextId: reloadContextId });
  await waitFor(() => evaluate(warmTab, `fetch(${JSON.stringify(cookedManifestPath)}).then(async (response) => {
    const manifest = await response.json();
    const bundle = manifest.bundles[${JSON.stringify(bundleName)}];
    return (await fetch(new URL(bundle.tar, new URL(${JSON.stringify(cookedManifestPath)}, location.href)))).ok;
  })`), "Chrome warms the cooked manifest and retired bundle");
  await devtools.close(warmTab);
  files.set(cookedManifestPath, cookedManifestAsset);
  files.delete(retiredPath);
  const reloaded = await engineUpdateTab(reloadContextId, false);
  await waitFor(() => evaluate(reloaded, `typeof window.swarmStatus === "function" && (() => {
    const view = swarmStatus();
    return view.engineVersion === ${JSON.stringify(engineVersion)} && view.engineUpdate.status === "idle" &&
      view.joined && view.connected === 1;
  })()`), "OTP drains, reloads, and rejoins on the deployed engine");
  const reloadedState = (await reports(devtools, [reloaded]))[0];
  assert.equal(reloadedState.joined, true);
  assert.equal(await evaluate(reloaded, 'sessionStorage.getItem("spire-engine-update-attempt")'), null);
  assert.ok(Number(await evaluate(reloaded, 'sessionStorage.getItem("spire-engine-update-test-reads")')) >= 3,
    "initial boot, update check, and post-reload boot all read engine metadata");
  const reloadedManifest = await evaluate(reloaded,
    `fetch(${JSON.stringify(cookedManifestPath)}).then((response) => response.json())`);
  assert.equal(reloadedManifest.bundles[bundleName].tar, bundle.tar,
    "Reload must revalidate the cooked manifest and see the replacement bundle");
  const workerUrls = await evaluate(reloaded, "window.controlWorkerUrls");
  assert.ok(workerUrls.includes(`/engine/${oldEngine}/out/worker.mjs`), JSON.stringify(workerUrls));
  assert.ok(workerUrls.includes(`/engine/${engineVersion}/out/worker.mjs`), JSON.stringify(workerUrls));
  assert.ok(workerUrls.every((path) => path.startsWith("/engine/") && path !== "/out/worker.mjs"),
    `Reload used an unpinned or unexpected worker: ${JSON.stringify(workerUrls)}`);
  const controlVmUrls = await evaluate(reloaded, 'JSON.parse(sessionStorage.getItem("spire-control-vm-urls"))');
  assert.ok(controlVmUrls.includes(`/engine/${oldEngine}/control_vm.mjs`), JSON.stringify(controlVmUrls));
  assert.ok(controlVmUrls.includes(`/engine/${engineVersion}/control_vm.mjs`), JSON.stringify(controlVmUrls));
  await devtools.close(reloaded);
  await devtools.call("Target.disposeBrowserContext", { browserContextId: reloadContextId });

  const mismatchVersion = engineVersion.startsWith("0") ? `1${engineVersion.slice(1)}` : `0${engineVersion.slice(1)}`;
  mountAlternateEngine(files, engineVersion, mismatchVersion, { shimStatus: false });
  const mismatchUrl = new URL(origin);
  mismatchUrl.searchParams.set("room", "engine-mismatch");
  const mismatchPeer = await devtools.open(mismatchUrl.href, undefined, mobile);
  await until([mismatchPeer], "mismatch room peer joins", ([view]) => view.joined);
  const { browserContextId: mismatchContextId } = await devtools.call("Target.createBrowserContext");
  const seededTab = await devtools.open(mismatchUrl.href, undefined, { browserContextId: mismatchContextId });
  await until([seededTab], "mismatch test browser context initializes", ([view]) => view.joined);
  const seededPublicKey = await evaluate(seededTab, "window.swarmStatus().publicKey");
  assert.ok(seededPublicKey, "seeded tab exposes its local admin public key");
  const mismatchOldScope = ["engine-mismatch", seededPublicKey, "f".repeat(64)];
  await cacheKeys(seededTab, 5, [mismatchOldScope]);
  await devtools.close(seededTab);
  const mismatchTab = await devtools.open(mismatchUrl.href, undefined, {
    ...mobile,
    browserContextId: mismatchContextId,
    init: `${mobile.init}; (() => {
      const fetch = window.fetch;
      window.fetch = async (url, options) => {
        const response = await fetch(url, options);
        if (url !== "/engine-version.json") return response;
        const metadata = await response.json();
        metadata.engine_version = ${JSON.stringify(mismatchVersion)};
        return Response.json(metadata);
      };
    })()`,
  });
  const mismatchState = await waitFor(async () => {
    const state = await evaluate(mismatchTab, "window.swarmStatus()");
    return state.error ? state : null;
  }, "mismatched compiled Popcorn VM rejects boot");
  assert.equal(mismatchState.joined, false);
  assert.equal(mismatchState.connected, 0);
  assert.equal(mismatchState.otpReady, false);
  assert.match(mismatchState.error, /Engine version mismatch/);
  await waitFor(() => evaluate(mismatchTab, 'Boolean(document.querySelector("[role=alert]"))'),
    "engine version mismatch error renders");
  assert.match(await evaluate(mismatchTab, 'document.querySelector("[role=alert]").textContent'), /Engine version mismatch/);
  assert.equal((await evaluate(mismatchPeer, "window.swarmStatus()")).connected, 0);
  assert.deepEqual(await cacheKeys(mismatchTab), [
    [[...mismatchOldScope, "test-record"]], [[...mismatchOldScope, "test-record"]],
  ]);
  await devtools.close(mismatchTab);
  await devtools.close(mismatchPeer);
  await devtools.call("Target.disposeBrowserContext", { browserContextId: mismatchContextId });

  await waitFor(() => evaluate(recovered, selectExperiment(local.manifest.id)), "the cached campaign round opens");
  await chartText(recovered, "Convergence", "Seed");
  await chartText(recovered, "Convergence", "Seed 101");
  await chartText(recovered, "Convergence", "Seed 102");
  await selectOption(recovered, "convergence-metric", "combat_hp");
  await chartText(recovered, "Convergence", "Mean Combat HP");
  const convergence = convergenceData(local.manifest, ordered(local.results).reverse(), "wins");
  assert.deepEqual(convergence.labels, ["Seed 101", "Seed 102"]);
  const wins = local.results.reduce((sum, { summary }) => sum + summary.wins, 0);
  assert.deepEqual(convergence.series[0].data, [100 * ordered(local.results)[0].summary.wins, 50 * wins]);
  await click(recovered, "copy-summary");
  assert.equal(await evaluate(recovered, 'document.querySelector("#export-notice").textContent'), "Summary copied.");
  const markdown = await evaluate(recovered, "window.copiedText");
  const total = Object.fromEntries(Object.keys(local.results[0].summary).map((field) =>
    [field, local.results.reduce((sum, { summary }) => sum + summary[field], 0)]));
  const win = 100 * total.wins / total.count;
  const meanHp = total.hp / total.count;
  const peerId = local.results[0].peer_id;
  for (const line of [
    "## Full-Run Self-Play experiment", `- Experiment ID: \`${local.manifest.id}\``,
    "- Seeds: 101–102", "- Chunks completed: 2/2", "- Status: Complete", "- Rollouts: 2",
    `- Win rate: ${win.toFixed(1)}%`, `- Mean terminal HP: ${meanHp.toFixed(1)}`,
    `- Mean Floors: ${(total.total_floors / total.count).toFixed(1)}`,
  ]) assert.ok(markdown.split("\n").includes(line), `Missing Markdown line ${line}`);

  await devtools.call("Browser.setDownloadBehavior", { behavior: "allow", downloadPath });
  await click(recovered, "export-json");
  const filename = join(downloadPath, `campaign_self_play-${shortExperiment(local.manifest.id)}.json`);
  const exported = await waitFor(async () => {
    try {
      return JSON.parse(await readFile(filename, "utf8"));
    } catch (error) {
      if (error.code !== "ENOENT") throw error;
    }
  }, "the browser downloads an experiment JSON file");
  assert.deepEqual(Object.fromEntries(Object.keys(total).map((key) => [key, exported.aggregate[key]])), total);
  assert.deepEqual([exported.aggregate.win, exported.aggregate.meanHp, exported.aggregate.chunksCompleted], [win, meanHp, 2]);
  const { aggregate, provenance, ...exportedRun } = exported;
  assert.equal(provenance.launchMode, "fresh");
  assert.equal(provenance.optimizerState, "fresh");
  assert.equal(provenance.seeds.initSeed, 101);
  assert.equal(provenance.parentModelRevision, null);
  assert.deepEqual(exportedRun, {
    manifest: local.manifest, lifecycle: local.lifecycle, panel: null, evalRole: null, status: "Complete",
    perPeer: [{ peerId, chunks: 2 }],
    chunks: ordered(local.results),
  });

  assert.equal(await evaluate(recovered, `workerBoots === 0 && swarmStatus().otpReady === true &&
    !performance.getEntriesByType("resource").some(({ name }) => new URL(name).pathname.includes("/rust_wasm/"))`), true);
  await evaluate(recovered, "window.allowReplayWorker = true");
  for (const [index, result] of ordered(local.results).entries()) {
    await evaluate(recovered, `document.querySelectorAll('button[aria-label^="Replay seed"]')[${index}].click()`);
    assert.equal(await evaluate(recovered, 'document.querySelector("#inspector-title + p").textContent.split(" ·")[0].trim()'), `Seed ${101 + index}`);
    await waitFor(() => evaluate(recovered, `(() => {
      const error = document.querySelector("#run-inspector [role=alert]");
      if (error) throw new Error(error.textContent);
      return document.querySelector("#inspector-verification")?.textContent === "Replayed from recorded actions";
    })()`), "the inspector replays the campaign seed");
    assert.equal(await evaluate(recovered, 'document.querySelector("#inspector-hp").textContent.split("/")[0]'),
      String(result.summary.hp));
    assert.equal(await evaluate(recovered, 'document.querySelector("#inspector-decisions").textContent'),
      String(result.summary.decisions));
    assert.equal(await evaluate(recovered, 'document.querySelector("#inspector-summary").dataset.outcome'),
      result.summary.wins ? "won" : result.summary.losses ? "lost" : "capped");
    await evaluate(recovered, 'document.querySelector("[data-floor-combat]").closest("button").click()');
    await waitFor(() => evaluate(recovered, 'Boolean(document.querySelector("#run-inspector .hand"))'),
      "the campaign combat scene renders the recorded opening hand");
    await evaluate(recovered, 'document.querySelector("#run-inspector button").click()');
    await waitFor(() => evaluate(recovered, '!document.querySelector("#run-inspector")'), "the inspector closes");
  }
  assert.equal(await evaluate(recovered, "window.workerBoots"), 1, "Both inspections reuse one replay worker");

  await evaluate(recovered, '[...document.querySelectorAll("button")].find(button => button.textContent.includes("All experiments")).click()');
  await waitFor(() => evaluate(recovered, 'Boolean(document.querySelector("[data-highlight-replay]"))'), "the overview surfaces a replay");
  await evaluate(recovered, 'document.querySelector("[data-highlight-replay]").click()');
  await waitFor(() => evaluate(recovered, 'document.getElementById("inspector-verification")?.textContent === "Replayed from recorded actions"'),
    "the overview opens a verified replay directly");
  await evaluate(recovered, 'document.querySelector("#run-inspector button").click()');
  assert.equal(await evaluate(recovered, 'document.querySelector("#comparison-title").parentElement.open && document.querySelector("#chart-ascension").value === "1"'), true);

  await evaluate(recovered, `(async () => {
    const { ReplayWorker } = await import(${JSON.stringify(`/engine/${encodeURIComponent(engineVersion)}/replay.mjs`)});
    const inspect = ReplayWorker.prototype.inspect;
    ReplayWorker.prototype.inspect = function (...args) {
      ReplayWorker.prototype.inspect = inspect;
      return Promise.reject(new Error("This experience or model is outside the retained replay window."));
    };
    document.querySelector("[data-highlight-replay]").click();
  })()`);
  await waitFor(() => evaluate(recovered, 'document.querySelector("#run-inspector [role=alert]")?.textContent.includes("Replay record unavailable")'),
    "the inspector explains unavailable experience");
  await evaluate(recovered, 'document.querySelector("#run-inspector button").click()');
  assert.equal(await evaluate(recovered, 'Boolean(document.querySelector("[data-highlight-replay]"))'), true);


  await evaluate(recovered, `(async () => {
    const { ReplayWorker } = await import(${JSON.stringify(`/engine/${encodeURIComponent(engineVersion)}/replay.mjs`)});
    const close = ReplayWorker.prototype.close;
    window.replayClosures = 0;
    ReplayWorker.prototype.close = function () {
      window.replayClosures++;
      return close.call(this);
    };
  })()`);
  await click(recovered, "show-settings");
  assert.equal(await evaluate(recovered, `(() => {
    window.confirm = () => false;
    const clear = document.querySelector("#clear-local-cache.danger");
    clear.click();
    return swarmStatus().experiments.length > 0;
  })()`), true);
  await evaluate(recovered, "window.confirm = () => true");
  await click(recovered, "clear-local-cache");
  const [empty] = await until([recovered], "Settings confirms the cache was cleared",
    ([view]) => view.joined && view.localStorageStatus.startsWith("Browser cache cleared"));
  assert.equal(await evaluate(recovered, "window.replayClosures"), 1);
  assert.deepEqual(empty.experiments, []);
  assert.equal(empty.selectedId, undefined);
  await devtools.close(recovered);
  const cleared = await devtools.open(recoveryUrl.href, undefined, mobile);
  const [afterClear] = await until([cleared], "room reconnects without cached records", ([view]) => view.joined);
  assert.equal(afterClear.experiments.length, 0);
  await devtools.close(cleared);

  const draft = await devtools.open(`${origin}/control.html?room=draft-phone`, `(() => {
    const room = document.querySelector("#room");
    room.value = "phone";
    room.dispatchEvent(new Event("input", { bubbles: true }));
  })()`, mobile);
  await until([draft], "Connect creates an admin key for the edited room", ([view]) => view.joined && view.canSign);
  const initialPin = await evaluate(draft, 'document.querySelector("#admin").value');
  assert.equal(await evaluate(draft, 'new URL(location.href).searchParams.get("room")'), "phone");
  await devtools.close(draft);

  const phone = await devtools.open(`${origin}/control.html?room=phone`, undefined, mobile);
  await until([phone], "reopening the room restores its key and deployed engine",
    ([view]) => view.joined && view.canSign && view.engineVersion === engineVersion);
  assert.equal(await evaluate(phone, "window.swarmStatus().publicKey"), initialPin);
  assert.equal(await evaluate(phone, 'document.querySelector("#debug")'), null);
  const chartPainted = `(() => {
    const canvas = document.querySelector("canvas");
    return canvas?.width > 0 && canvas?.height > 0 &&
      canvas.getContext("2d").getImageData(0, 0, canvas.width, canvas.height).data.some((value) => value !== 0);
  })()`;
  assert.equal(await evaluate(phone, `Boolean(document.getElementById("empty-title")) &&
    !document.querySelector("canvas, #chart-source, #export-comparison")`), true);
  await click(phone, "show-swarm");
  await waitFor(() => evaluate(phone, chartPainted), "the throughput Chart.js canvas paints");
  assert.equal(await evaluate(phone, `(() => {
    const nav = document.querySelector(".primary-nav");
    return innerWidth === 390 && nav.getBoundingClientRect().bottom === innerHeight &&
      nav.querySelectorAll("button").length === 3 && getComputedStyle(nav).position === "fixed";
  })()`), true);
  const chartInk = 'window.chartInk.get(document.querySelector("canvas"))';
  const emulateScheme = (value) => devtools.call("Emulation.setEmulatedMedia", {
    features: [{ name: "prefers-color-scheme", value }],
  }, phone.sessionId);
  await emulateScheme("light");
  await waitFor(() => evaluate(phone, `${chartInk} === "#5d675e"`), "light chart tick ink");
  await emulateScheme("dark");
  await waitFor(() => evaluate(phone, `${chartInk} === "#b0baad"`), "existing chart redraws with dark tick ink");
  await emulateScheme("light");
  assert.equal(await evaluate(phone, '!document.querySelector("#experiments") && !!document.querySelector("#worker-view")'), true);
  await click(phone, "show-experiments");
  assert.equal(await evaluate(phone, '!!document.querySelector("#experiments") && !document.querySelector("#worker-view")'), true);
  assert.equal(await evaluate(phone, "window.workerBoots"), 0);
  await click(phone, "show-settings");
  const backup = await evaluate(phone, `(async () => {
    const original = URL.createObjectURL;
    const click = HTMLAnchorElement.prototype.click;
    try {
      HTMLAnchorElement.prototype.click = () => {};
      const captured = new Promise((resolve) => {
        URL.createObjectURL = (blob) => { resolve(blob.text()); return original(blob); };
      });
      document.querySelector("#backup").click();
      return await captured;
    } finally {
      URL.createObjectURL = original;
      HTMLAnchorElement.prototype.click = click;
    }
  })()`);
  await click(phone, "show-swarm");
  await click(phone, "invite");
  const invite = new URL(await waitFor(() => evaluate(phone, "window.copiedText"), "signed invite copied"));
  assert.equal(invite.pathname, "/");
  assert.deepEqual([...invite.searchParams.keys()].sort(), ["admin", "invite", "mode", "room", "signaling"]);
  assert.match(invite.searchParams.get("admin"), /^[0-9a-f]{64}$/);
  assert.equal(invite.hash, "");
  assert.equal(await evaluate(phone, "window.copiedText"), invite.href);
  await click(phone, "show-experiments");
  await launchCampaign(devtools, phone, 9);
  const [queued] = await until([phone], "signed manifest queued before workers connect", ([view]) =>
    view.manifest && view.activeWorkers === 0 && view.lifecycle.status === "active");
  assert.equal(queued.manifest.engine_version, engineVersion);
  await waitFor(() => evaluate(phone, `document.querySelector('[data-experiment-series="${queued.manifest.series_id}"] .badge')?.textContent === "Queued"`),
    "queued lifecycle renders");
  const workerSetup = `(${instrumentWorker.toString()})()`;
  const workerInvite = new URL(invite);
  workerInvite.searchParams.set("workers", "2");
  const { browserContextId: phoneWorkers } = await devtools.call("Target.createBrowserContext");
  const first = await devtools.open(workerInvite.href, undefined, { browserContextId: phoneWorkers, init: workerSetup });
  const second = await devtools.open(workerInvite.href, undefined, { browserContextId: phoneWorkers, init: workerSetup });
  const tabs = [phone, first, second];
  await until(tabs, "phone and both compute peers in full mesh", ([view, a, b]) =>
    view.source === "live" && view.activeWorkers === 4 &&
    [a, b].every(({ connected, manifest, claimsIssued, locallyRecoveredChunks }) => connected === 2 &&
      manifest?.id === queued.manifest.id && claimsIssued > 0 && locallyRecoveredChunks.length === 0)).catch(async (error) => {
    const states = await reports(devtools, tabs);
    throw new Error(`${error.message}: ${JSON.stringify(states.map(({ experiments, ...report }) => report))}`, { cause: error });
  });
  assert.equal(await evaluate(first, 'document.querySelector("#launch, [data-series-action], #pause, #cancel") === null'), true);
  await waitFor(() => evaluate(first, `[...document.querySelectorAll("#contributor-view li")].some((item) =>
    item.textContent.includes("Full-Run Self-Play") && item.textContent.includes("Round 1/"))`), "active contributor work renders");

  // Send through negotiated DataChannels from the worker's page, including its own unrelated signing key.
  const { type, protocol_version, room, signature, ...body } = queued.manifest;
  const candidate = { ...body, id: "unauthorized:1", series_id: "unauthorized" };
  const wrongKeyManifest = await wrongKeyAdminMessage("manifest", candidate, "main");
  const unsignedManifest = { ...wrongKeyManifest };
  delete unsignedManifest.signature;
  await evaluate(first, `window.sendAsWorker(${JSON.stringify(wrongKeyManifest)})`);
  await evaluate(first, `window.sendAsWorker(${JSON.stringify(unsignedManifest)})`);
  await until([phone, second], "unsigned and wrong-key publications rejected", (snapshots) =>
    snapshots.every((report) => report.rejected >= 2 && report.manifest?.id === queued.manifest.id));
  for (const tab of [phone, second]) {
    assert.equal(await evaluate(tab, "Promise.resolve(window.swarmStatus()).then(({ experiments }) => experiments.length)"), 1);
  }

  await Promise.all([first, second].map((tab) => evaluate(tab, "window.releaseChunks()")));
  const [running] = await until(tabs, "live partial progress and measured throughput", ([view, a, b]) =>
    view.manifest && view.results.length > 0 && view.results.length < view.manifest.chunk_count && view.simsPerSec > 0 &&
    view.compute.every((peer) => peer.slotSimsPerSec.some((value) => value > 0)) &&
    [a, b].every(({ manifest }) => manifest?.id === view.manifest.id));
  assert.equal(running.manifest.chunk_count, 9);
  assert.equal(running.runtime, "control_plane");
  assert.equal(running.workers, 0);
  for (const status of ["paused", "canceled"]) {
    const body = { manifest_id: running.manifest.id, status, revision: 1 };
    const wrongKeyLifecycle = await wrongKeyAdminMessage("lifecycle", body, "main");
    const unsignedLifecycle = { ...wrongKeyLifecycle };
    delete unsignedLifecycle.signature;
    await evaluate(first, `window.sendAsWorker(${JSON.stringify(wrongKeyLifecycle)})`);
    await evaluate(first, `window.sendAsWorker(${JSON.stringify(unsignedLifecycle)})`);
  }
  await until([phone, second], "unsigned and wrong-key lifecycle commands rejected", (snapshots) =>
    snapshots.every(({ rejected, lifecycle }) => rejected >= 6 &&
      lifecycle.status === "active" && lifecycle.revision === 0));

  await evaluate(phone, selectExperiment(running.manifest.id));
  await waitFor(() => evaluate(phone, `Boolean(document.querySelector('.run-list [aria-label^="Replay seed"]'))`),
    "experiment detail renders replayable chunk results");
  assert.equal(await evaluate(phone, `(() => {
    const row = document.querySelector(".run-list li");
    const replay = row.querySelector("button").getBoundingClientRect();
    const technical = row.querySelector("details");
    technical.querySelector("summary").click();
    return replay.right <= innerWidth && replay.height >= 44 && document.documentElement.scrollWidth === innerWidth &&
      technical.textContent.includes("Peer") && technical.textContent.includes("Digest");
  })()`), true);
  await click(phone, "show-experiments");

  await seriesAction(phone, running.manifest.series_id, "pause");
  const [, pausedA, pausedB] = await until(tabs, "signed pause applied", (views) =>
    views.every(({ lifecycle }) => lifecycle.status === "paused" && lifecycle.revision === 1));
  await delay(1500);
  const [pausedPhone, laterA, laterB] = await reports(devtools, tabs);
  assert.deepEqual([laterA.claimsIssued, laterB.claimsIssued], [pausedA.claimsIssued, pausedB.claimsIssued]);
  assert.ok(pausedPhone.results.length > 0 && pausedPhone.results.length < running.manifest.chunk_count);

  await seriesAction(phone, running.manifest.series_id, "resume");
  await until(tabs, "signed resume applied", (views) =>
    views.every(({ lifecycle }) => lifecycle.status === "active" && lifecycle.revision === 2));
  const replay = await evaluate(phone, "window.signedCommands.find(({ status }) => status === 'paused')");
  assert.ok(replay.signature);
  await evaluate(first, `window.sendAsWorker(${JSON.stringify(replay)})`);
  const completed = await until(tabs, "the completed chunks reach every peer", (views) =>
    views.every(({ done }) => done));
  const stripPeer = (results) => ordered(results).map(({ peer_id: _, ...result }) => result);
  for (const report of completed) {
    assert.deepEqual(stripPeer(report.results), stripPeer(completed[0].results));
    assert.equal(report.lifecycle.revision, 2);
  }
  assert.ok(completed.slice(1).every(({ locallyExecuted }) => locallyExecuted > 0));

  await launchCampaign(devtools, phone, 9);
  const [newRun] = await until(tabs, "second experiment running", ([view, a, b]) =>
    view.manifest?.id !== running.manifest.id && view.results.length > 0 && view.results.length < view.manifest.chunk_count &&
    [a, b].every((worker) => worker.experiments.some(({ manifest }) => manifest.id === view.manifest.id)));
  const select = selectExperiment(newRun.manifest.id);
  await seriesAction(phone, newRun.manifest.series_id, "cancel");
  const [, canceledA, canceledB] = await until(tabs, "signed cancel and partial results", (views) =>
    views[0].results.length > 0 &&
    views.every(({ experiments }) => experiments.some(({ lifecycle, manifest }) => lifecycle.status === "canceled" &&
      lifecycle.revision === 1 && manifest.id === newRun.manifest.id)));
  await delay(1500);
  const [, finalA, finalB] = await reports(devtools, tabs);
  const secondRunClaims = (view) => view.experiments.find(({ manifest }) => manifest.id === newRun.manifest.id).claimsIssued;
  assert.deepEqual([finalA, finalB].map(secondRunClaims), [canceledA, canceledB].map(secondRunClaims));
  await Promise.all([first, second].map((tab) => devtools.close(tab)));

  const [disconnected] = await until([phone], "phone shows stale/store-only", ([view]) =>
    view.source === "stale/store-only" && view.activeWorkers === 0 && view.results.length > 0);
  assert.ok(disconnected.results.length < newRun.manifest.chunk_count);
  assert.equal(await evaluate(phone, `workerBoots === 0 && swarmStatus().otpReady === true &&
    !performance.getEntriesByType("resource").some(({ name }) => new URL(name).pathname.includes("/rust_wasm/"))`), true);
  await devtools.close(phone);
  invite.pathname = "/control.html";
  invite.searchParams.delete("mode");
  const reader = await devtools.open(invite.href, undefined, { ...mobile, browserContextId: phoneWorkers });
  await waitFor(() => evaluate(reader, select), "the reopened PWA restores the canceled manifest");
  const [restored] = await until([reader], "observer reads the canceled round from IndexedDB", ([view]) =>
    view.joined && view.connected === 0 && view.lifecycle?.status === "canceled" && view.locallyRecoveredChunks.length > 0);
  assert.equal(restored.source, "stale/store-only");
  assert.deepEqual(ordered(restored.results), ordered(disconnected.results));
  await waitFor(() => evaluate(reader, `document.querySelectorAll('.run-list [aria-label^="Replay seed"]').length === ${restored.results.length}`),
    "restored results render");
  await click(reader, "show-experiments");
  await waitFor(() => evaluate(reader, 'document.querySelector(".status-label").textContent.trim() === "Read-only"'),
    "observer status shows read-only access", 10_000);

  assert.equal(await evaluate(reader, `(async () => {
    await navigator.serviceWorker.ready;
    const manifest = await (await fetch("./manifest.webmanifest")).json();
    return manifest.display === "standalone" && manifest.icons.length === 2 &&
      document.documentElement.scrollWidth <= innerWidth && workerBoots === 0 &&
      swarmStatus().otpReady === true &&
      !performance.getEntriesByType("resource").some(({ name }) => new URL(name).pathname.includes("/rust_wasm/"));
  })()`), true);
  await click(reader, "show-settings");
  await evaluate(reader, `(() => {
    const input = document.querySelector("#key-file");
    const transfer = new DataTransfer();
    transfer.items.add(new File([${JSON.stringify(backup)}], "room-key.json", { type: "application/json" }));
    input.files = transfer.files;
    input.dispatchEvent(new Event("change", { bubbles: true }));
  })()`);
  await until([reader], "offline observer imports the admin backup", ([view]) => view.canSign);
  await devtools.close(reader);
  await devtools.call("Target.disposeBrowserContext", { browserContextId: phoneWorkers });

  const contributor = await devtools.open(`${origin}/?room=contributor`);
  await until([contributor], "contributor starts as a zero-worker admin", ([view]) =>
    view.joined && view.canSign && view.workers === 0);
  await click(contributor, "new-experiment");
  assert.deepEqual(await evaluate(contributor, `[
    ...["rounds", "runs", "simulations"].map(id => document.getElementById(id).value),
    document.querySelector('input[name="launch_mode"]:checked').value,
    document.querySelector("#starting") === null,
  ]`), ["3", "8", "4", "fresh", true]);
  await evaluate(contributor, `document.querySelector("#runs").value = 1;
    document.querySelector("#rounds").value = 1;
    document.querySelector("#simulations").value = 1;
    document.querySelector("#eval-runs").value = 0`);
  await click(contributor, "launch");
  const [campaign] = await until([contributor], "default campaign experiment queues", ([view]) => view.manifest && view.workers === 0);
  assert.match(campaign.manifest.model_revision, /^[0-9a-f]{64}$/);
  assert.equal(campaign.manifest.round, 1);
  assert.equal(campaign.manifest.simulations, 1);
  assert.equal(campaign.manifest.workload, "campaign_self_play");
  await click(contributor, "show-swarm");
  const noWasm = `!performance.getEntriesByType("resource").some(({ name }) =>
    new URL(name).pathname.includes("/rust_wasm/"))`;
  assert.equal(await evaluate(contributor, noWasm), true);
  await evaluate(contributor, `(${holdLearnedChunk.toString()})()`);
  await selectOption(contributor, "worker-count", "1");
  await click(contributor, "start-contributing");
  await waitFor(() => evaluate(contributor, "window.learnedChunkHeld"), "the running chunk holds its first lease");
  const previousClaims = await evaluate(contributor, "swarmStatus().claimsIssued");
  assert.deepEqual(await evaluate(contributor, "window.resumeLeaseTimer()"), {
    expired: true, renewed: true, claimsIssued: previousClaims + 1,
  });
  await evaluate(contributor, "window.releaseLearnedChunk()");
  await until([contributor], "local compute completes the queued chunk", ([view]) =>
    view.joined && view.workers === 1 && view.results.length === 1 && view.locallyExecuted === 1);
  const snapshots = await evaluate(contributor, `Array.from({ length: 50 }, () => {
    const { activeWorkers, compute, peerId, simsPerSec } = swarmStatus();
    return { activeWorkers, peerIds: compute.map((peer) => peer.peerId), peerId, simsPerSec };
  })`);
  assert(snapshots[0].simsPerSec > 0);
  for (const { activeWorkers, peerIds, peerId, simsPerSec } of snapshots) {
    assert.equal(activeWorkers, 1);
    assert.deepEqual(peerIds, [peerId]);
    assert.equal(simsPerSec, snapshots[0].simsPerSec);
  }
  await waitFor(() => evaluate(contributor, 'document.querySelectorAll(".device-node").length === 1'),
    "one local browser node renders while contributing", 10_000);
  assert.equal(await evaluate(contributor, noWasm), false);
  await click(contributor, "stop-contributing");
  await until([contributor], "stopping returns to control and preserves the result", ([view]) =>
    view.joined && view.canSign && view.runtime === "control_plane" && view.workers === 0 && view.results.length === 1);
  await click(contributor, "show-experiments");
  await waitFor(() => evaluate(contributor, selectExperiment(campaign.manifest.id)), "contributor opens the campaign run");
  await waitFor(() => evaluate(contributor, `Boolean(document.querySelector('button[aria-label="Replay seed 101"]'))`),
    "inspect action renders");
  await evaluate(contributor, `document.querySelector('button[aria-label="Replay seed 101"]').click()`);
  await waitFor(() => evaluate(contributor, `(() => {
    const error = document.querySelector("#run-inspector [role=alert]");
    if (error) throw new Error(error.textContent);
    return document.querySelector("#inspector-verification")?.textContent === "Replayed from recorded actions";
  })()`), "the inspector replays the locally stored campaign experience", 60_000);
  await evaluate(contributor, 'document.querySelector("#run-inspector button").click()');
  await until([contributor], "campaign training finishes",
    ([view]) => view.experiments[0].training);
  await devtools.close(contributor);
  const enabled = await devtools.open(`${origin}/?room=contributor`);
  const [learned] = await until([enabled], "a new session restores the campaign training report",
    ([view]) => view.experiments[0]?.training);
  assert.equal(learned.learnedModels.length, 1);
  const contributorKeys = async () => (await cacheKeys(enabled))
    .map((keys) => keys.filter(([room]) => room === "contributor"));
  assert.ok((await contributorKeys()).every((keys) => keys.length > 0));
  await click(enabled, "show-settings");
  await evaluate(enabled, "window.confirm = () => true");
  await click(enabled, "clear-local-cache");
  await until([enabled], "clearing a learned run drops its in-memory state",
    ([view]) => view.localStorageStatus.startsWith("Browser cache cleared") &&
      !view.experiments.length && !view.learnedModels.length && !view.selectedId);
  await delay(1200);
  assert.deepEqual(await contributorKeys(), [[], []], "Learning tick leaves both IndexedDB stores clear");
  await devtools.close(enabled);

  console.log(JSON.stringify({
    browser: browser.product, viewport: "390 × 844", unauthorizedMessagesRejectedPerRecipient: 6,
    computePeers: running.compute.length, activeWorkers: running.activeWorkers,
    observedSimsPerSec: running.simsPerSec, pausedAtReportedChunks: pausedPhone.results.length,
    agreedChunks: completed[0].results.length, canceledAtCachedChunks: restored.locallyRecoveredChunks.length,
    defaultRoom: "main", workersAtLaunch: queued.activeWorkers, freshObserver: restored.source, controlWorkerBoots: 0,
    indexedDbRecoveredAndSynced: local.results.length, exportedChunks: exported.chunks.length,
    verifiedSeedReplays: 2,
  }, null, 2));
}

const files = await loadSwarmAssets(options["skip-build"]);

const { engine_version: engineVersion } = JSON.parse(files.get("/engine-version.json").raw);
mountAlternateEngine(files, engineVersion, "0".repeat(64));
// Make the legacy unpinned cache path unusable so stale `/out/` assets cannot silently satisfy a reload.
const unpinnedWorker = files.get("/out/worker.mjs");
files.set("/out/worker.mjs", { ...unpinnedWorker, raw: Buffer.from("throw new Error('stale unpinned Popcorn worker');") });
const directory = await mkdtemp(join(tmpdir(), "spire-control-store-"));
let service;
try {
  service = await serve(files, { attach: attachRelay });
  await withChrome(options.chrome, (devtools, browser) =>
    exercise(devtools, browser, service.origin, engineVersion, directory, files));
} finally {
  if (service) {
    for (const socket of service.relay.clients) socket.terminate();
    service.relay.close();
    service.server.closeAllConnections();
    service.server.close();
  }
  await rm(directory, { recursive: true, force: true });
}
