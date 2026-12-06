import assert from "node:assert/strict";
import { mkdtemp, readFile, rm } from "node:fs/promises";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { setTimeout as delay } from "node:timers/promises";
import { parseArgs } from "node:util";
import { durabilityPath } from "../signaling/durability.mjs";
import { attachRelay } from "../signaling/local.mjs";
import { localDurability } from "../signaling/storage_local.mjs";
import { convergenceData, gameplayStats, progressData, shortExperiment, summary } from "../ui/src/metrics.js";
import { launchCombatReference, reports, selectExperiment, waitFor, withChrome } from "./chrome.mjs";
import { loadSwarmAssets, serve } from "./hosting.mjs";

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
  Object.defineProperty(navigator, "clipboard", {
    value: { writeText: async (value) => { window.copiedText = value; } },
  });
  window.Worker = class extends window.Worker {
    constructor(...args) {
      window.workerBoots++;
      if (!window.allowReplayWorker) throw new Error("The phone control plane attempted to boot a compute worker");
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
  CanvasRenderingContext2D.prototype.fillText = function (text, ...args) {
    if (!window.chartText.has(this.canvas)) window.chartText.set(this.canvas, new Set());
    window.chartText.get(this.canvas).add(String(text));
    return fillText.call(this, text, ...args);
  };
}

async function holdLearnedChunk() {
  const { maxLeaseMs } = await import("/protocol.mjs");
  const { TacticalExperience } = await import("/tactical_experience.mjs");
  const run = TacticalExperience.prototype.run;
  const held = Promise.withResolvers();
  window.releaseLearnedChunk = held.resolve;
  TacticalExperience.prototype.run = async function (...args) {
    window.learnedChunkHeld = true;
    await held.promise;
    return run.apply(this, args);
  };
  const interval = window.setInterval;
  window.setInterval = (callback, ms, ...args) => {
    if (ms === maxLeaseMs / 3) {
      window.resumeLeaseTimer = () => {
        const now = Date.now;
        Date.now = () => now() + maxLeaseMs + 1;
        try {
          const expired = swarmStatus().leases.length === 0;
          callback(...args);
          const { leases, claimsIssued } = swarmStatus();
          return { expired, renewed: leases.length === 1, claimsIssued };
        } finally {
          Date.now = now;
        }
      };
    }
    return interval(callback, ms, ...args);
  };
}

async function instrumentWorker() {
  const { WorkerPool } = await import("./worker_pool.mjs");
  const run = WorkerPool.prototype.run;
  const { promise, resolve } = Promise.withResolvers();
  window.releaseChunks = resolve;

  // Make the workers discover the queued manifest via WebRTC, even if the phone already indexed it.
  const fetch = window.fetch;
  window.fetch = (resource, options) => {
    if (options?.method === "GET" && new URL(resource, location).pathname.endsWith("/index")) {
      return Promise.resolve(Response.json({}));
    }
    return fetch(resource, options);
  };
  // Preserve actual BEAM execution and leave time for mid-run commands on fast hosts.
  WorkerPool.prototype.run = async function (...args) {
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
  window.sendInvalidAdmin = async (type, body) => {
    const { signAdmin } = await import("./protocol.mjs");
    const room = new URLSearchParams(location.search).get("room");
    const keys = await crypto.subtle.generateKey("Ed25519", false, ["sign", "verify"]);
    const message = await signAdmin(type, body, room, keys.privateKey);
    window.sendAsWorker(message);
    delete message.signature;
    window.sendAsWorker(message);
  };
}

async function cacheRecords(version, records) {
  const db = await new Promise((resolve, reject) => {
    const request = indexedDB.open("spire-swarm", version);
    request.onupgradeneeded = () => {
      for (const name of ["tier1", "experience"]) {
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

function exactParity(report, reference) {
  assert.equal(report.results.length, 32);
  for (const { digest, summary, chunk_index } of report.results) {
    assert.deepEqual({ ...summary, digest }, reference.results[chunk_index], `chunk ${chunk_index}`);
  }
}

async function exercise(devtools, browser, origin, reference, storageProbe, downloadPath) {
  const evaluate = (tab, script) => devtools.evaluate(tab.sessionId, script);
  const cacheKeys = (tab, version = 3, scopes = []) =>
    evaluate(tab, `(${cacheRecords.toString()})(${version}, ${JSON.stringify(
      scopes.map((scope) => ({ scope, key: [...scope, "test-record"] })),
    )})`);
  const click = (tab, id) => waitFor(() => evaluate(tab, `(() => {
    const button = document.getElementById(${JSON.stringify(id)});
    if (!button || button.disabled) return false;
    button.click();
    return true;
  })()`), `#${id} is ready`);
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
  await waitFor(() => evaluate(unpinned, 'document.querySelector("#status").textContent === "Open a worker invite to join main."'),
    "a fresh worker requires a trusted pin");
  assert.equal(await evaluate(unpinned, "window.workerBoots"), 0);
  assert.equal(await evaluate(unpinned, "window.swarmStatus().then(({ joined }) => joined)"), false);
  const legacyScope = ["legacy-room", "legacy-pin"];
  assert.deepEqual(await cacheKeys(unpinned, 2, [legacyScope]), [
    [[...legacyScope, "test-record"]], [[...legacyScope, "test-record"]],
  ]);
  await devtools.close(unpinned);

  const main = await devtools.open(origin, undefined, mobile);
  await until([main], "main connects and loads signing authority on page load",
    ([view]) => view.joined && view.canSign && view.engineVersion && view.room === "main");
  assert.equal(await evaluate(main, 'document.querySelector("#room")'), null);
  await click(main, "new-experiment");
  assert.equal(await evaluate(main, 'document.querySelector("#launch").disabled'), false);
  assert.equal(await evaluate(main, `(() => {
    const dialog = document.querySelector("dialog[open]");
    return dialog.getBoundingClientRect().width <= innerWidth && dialog.scrollWidth === dialog.clientWidth;
  })()`), true);
  assert.deepEqual(await evaluate(main, `[
    document.querySelector("#new-title").textContent,
    document.querySelector("#runs").valueAsNumber,
    document.querySelector("#simulations").valueAsNumber,
    document.querySelector("#workload") === null,
    document.querySelector("#starting").value,
  ]`), ["Tactical Self-Play", 32, 4, true, "fresh"]);
  assert.deepEqual(await evaluate(main, `["ascension", "width", "layers", "heads", "learning-rate", "eval-runs", "eval-start-seed"]
    .map(id => document.getElementById(id).valueAsNumber)`), [0, 16, 1, 2, 0.003, 16, 1_000_000]);
  assert.equal(await evaluate(main, 'document.querySelector("#experiment-label").maxLength'), 48);
  await evaluate(main, 'document.querySelector("#heads").value = 3');
  await click(main, "launch");
  assert.match(await evaluate(main, 'document.querySelector("#experiment [role=alert]").textContent'), /Heads must divide Width/);
  await evaluate(main, `
    document.querySelector("#heads").value = 2;
    document.querySelector("#eval-start-seed").value = 196;
  `);
  await click(main, "launch");
  assert.match(await evaluate(main, 'document.querySelector("#experiment [role=alert]").textContent'), /outside the training range \(101–196\)/);
  assert.equal(await evaluate(main, 'window.swarmStatus().experiments.length'), 0);
  await click(main, "heuristic-benchmark");
  assert.equal(await evaluate(main, 'document.querySelector("#runs").valueAsNumber'), 512);
  await selectOption(main, "workload", "run");
  assert.equal(await evaluate(main, 'document.querySelector("#runs").valueAsNumber'), 128);
  await evaluate(main, 'document.querySelector("#runs").value = 2; document.querySelector("#ascension").value = 1');
  await click(main, "launch");
  const [withoutStorage] = await until([main], "signed launch without durable storage",
    ([view]) => view.manifest && view.storageStatus.startsWith("Durable storage unavailable."));
  assert.equal(withoutStorage.manifest.ascension, 1);
  await click(main, "pause");
  await until([main], "signed pause saved", ([view]) => !view.busy && view.lifecycle.status === "paused");
  await click(main, "resume");
  await until([main], "signed resume saved", ([view]) => !view.busy && view.lifecycle.revision === 2);
  await click(main, "invite");
  const defaultInvite = new URL(await evaluate(main, "window.copiedText"));
  assert.equal(defaultInvite.searchParams.get("room"), "main");
  const workerBrowser = { browserContextId: workerContextId };
  const invited = await devtools.open(defaultInvite.href, undefined, workerBrowser);
  await until([invited], "the invite auto-connects the worker",
    ([view]) => view.joined && view.room === "main" && view.connected === 1);
  assert.ok((await cacheKeys(invited)).flat().every(([room]) => room !== legacyScope[0]),
    "Opening v3 drops records from both legacy stores");
  assert.equal(await evaluate(invited, 'Object.keys(localStorage).some((key) => key.startsWith("spire-admin:"))'), false);
  const [finished] = await until([main], "the signed run completes without durable storage",
    ([view]) => view.results.length === 2 && view.storageStatus.startsWith("Durable storage unavailable."));
  assert.equal(await evaluate(main, `performance.getEntriesByType("resource").filter(({ name }) =>
    new URL(name).pathname === "/rooms/main/index").length`), 1);
  await devtools.close(invited);
  const cached = await devtools.open(`${origin}/swarm.html`, undefined, workerBrowser);
  await until([cached], "the worker uses its saved public pin on a bare URL",
    ([view]) => view.joined && view.room === "main" && view.connected === 1);
  await devtools.close(cached);
  await devtools.call("Target.disposeBrowserContext", { browserContextId: workerContextId });
  const oldEngine = "0".repeat(64);
  const oldScope = ["main", finished.publicKey, oldEngine];
  const otherScopes = [["main", "f".repeat(64), oldEngine], ["other-room", finished.publicKey, oldEngine]];
  await cacheKeys(main, 3, [oldScope, ...otherScopes]);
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
  assert.equal(local.storageEnabled, false);
  assert.equal(local.durableChunks.length, 0);
  await waitFor(() => evaluate(recovered, 'document.querySelector("#chart-workload")?.value === "run"'),
    "restored heuristic workload renders");
  assert.equal(await evaluate(recovered, 'document.querySelector("#chart-ascension").value'), "1");
  assert.equal(await evaluate(recovered, `(() => {
    const region = document.querySelector('[aria-label="Experiment Comparison table"]');
    return region.scrollWidth > region.clientWidth && document.documentElement.scrollWidth === innerWidth;
  })()`), true);
  assert.deepEqual(await evaluate(recovered, '[...document.querySelector("#chart-metric").options].map(({text}) => text)'),
    ["Act II %", "Act III %", "Win %", "Mean HP"]);
  assert.equal(await evaluate(recovered, 'document.querySelector("#chart-metric").value'), "act_ii");
  await chartText(recovered, "Progress Across Runs", "Run / Round #");
  await chartText(recovered, "Progress Across Runs", `#1 · ${shortExperiment(local.manifest.id)}`);
  await evaluate(recovered, `(() => {
    const canvas = document.querySelector('canvas[aria-label="Progress Across Runs"]');
    const rect = canvas.getBoundingClientRect();
    canvas.dispatchEvent(new MouseEvent("mousemove", {
      bubbles: true, clientX: rect.left + rect.width / 2, clientY: rect.top + rect.height / 2,
    }));
  })()`);
  const actII = 100 * local.results.reduce((sum, { summary }) => sum + summary.act_ii, 0) / 2;
  for (const text of [
    `Act II %: ${actII}%`, `Experiment: ${local.manifest.id}`, "Workload: Campaign", "2 / 2 runs",
  ]) await chartText(recovered, "Progress Across Runs", text);
  await click(recovered, "copy-comparison");
  const comparison = await evaluate(recovered, "window.copiedText");
  assert.match(comparison, /Campaign · Ascension 1/);
  assert.ok(comparison.includes(local.manifest.id));
  await devtools.call("Browser.setDownloadBehavior", { behavior: "allow", downloadPath });
  await click(recovered, "export-comparison");
  const table = await waitFor(async () => {
    try {
      return JSON.parse(await readFile(join(downloadPath, "run-a1-comparison.json"), "utf8"));
    } catch (error) {
      if (error.code !== "ENOENT") throw error;
    }
  }, "the browser downloads the filtered comparison JSON");
  assert.deepEqual([table.workload, table.ascension, table.rows.length], ["run", 1, 1]);
  assert.deepEqual([table.rows[0].seriesId, table.rows[0].runsCompleted, table.rows[0].status],
    [local.manifest.id, 2, "Complete"]);
  await evaluate(recovered, 'document.querySelector("[data-series] button").click()');
  assert.ok(await evaluate(recovered, 'Boolean(document.querySelector("#copy-summary"))'));
  await evaluate(recovered, '[...document.querySelectorAll("button")].find(button => button.textContent.includes("All experiments")).click()');
  await selectOption(recovered, "chart-workload", "tactical_self_play");
  assert.deepEqual(await evaluate(recovered, '[...document.querySelector("#chart-metric").options].map(({text}) => text)'),
    ["Win %", "Mean HP", "Training loss"]);
  assert.equal(await evaluate(recovered, 'document.querySelector("#chart-metric").value'), "wins");

  const { browserContextId: syncContextId } = await devtools.call("Target.createBrowserContext");
  const older = await devtools.open(recoveryUrl.href, undefined, {
    ...mobile, browserContextId: syncContextId,
    init: `${mobile.init}; (() => {
      const fetch = window.fetch;
      window.fetch = async (url, options) => {
        const response = await fetch(url, options);
        if (url !== "/swarm-reference.json") return response;
        const reference = await response.json();
        reference.manifest.engine_version = ${JSON.stringify(oldEngine)};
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
    'document.querySelector("#engine-mismatch")?.textContent === "Peer on different engine — reload that tab"'),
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

  const expectedGameplay = gameplayStats(summary(local.results), "run");
  const visibleGameplay = `[...document.querySelectorAll('dl[aria-label="Gameplay stats"] > div')].map((stat) =>
    [stat.firstElementChild.textContent, stat.lastElementChild.textContent])`;
  assert.deepEqual(await evaluate(recovered, visibleGameplay), expectedGameplay);
  assert.match(await evaluate(recovered, 'document.querySelector(".experiment-row").textContent'), /2 \/ 2 runs/);
  assert.doesNotMatch(await evaluate(recovered, 'document.querySelector("#experiments").textContent'), /durable/i);
  await evaluate(recovered, selectExperiment(local.manifest.id));
  assert.deepEqual(await evaluate(recovered, visibleGameplay), expectedGameplay);
  assert.match(await evaluate(recovered, 'document.querySelector(".page-head").textContent'), /2 \/ 2 runs/);
  assert.doesNotMatch(await evaluate(recovered, 'document.querySelector("#experiments").textContent'), /durable/i);
  assert.equal(await evaluate(recovered, 'document.querySelector("#convergence-metric").value'), "act_ii");
  await chartText(recovered, "Convergence", "Seed range");
  await chartText(recovered, "Convergence", "Seed 101");
  await chartText(recovered, "Convergence", "Seed 102");
  await selectOption(recovered, "convergence-metric", "hp");
  await chartText(recovered, "Convergence", "Mean HP");
  const convergence = convergenceData(local.manifest, ordered(local.results).reverse(), "act_ii");
  assert.deepEqual(convergence.labels, ["Seed 101", "Seed 102"]);
  assert.deepEqual(convergence.series[0].data, [100 * ordered(local.results)[0].summary.act_ii, actII]);
  await click(recovered, "copy-summary");
  assert.equal(await evaluate(recovered, 'document.querySelector("#export-notice").textContent'), "Summary copied.");
  const markdown = await evaluate(recovered, "window.copiedText");
  const total = Object.fromEntries(Object.keys(local.results[0].summary).map((field) =>
    [field, local.results.reduce((sum, { summary }) => sum + summary[field], 0)]));
  const win = 100 * total.wins / total.count;
  const meanHp = total.hp / total.count;
  const peerId = local.results[0].peer_id;
  for (const line of [
    "## Campaign experiment", `- Experiment ID: \`${local.manifest.id}\``,
    "- Seeds: 101–102", "- Chunks completed: 2/2", "- Status: Complete", "- Rollouts: 2",
    `- Win rate: ${win.toFixed(1)}%`, `- Mean terminal HP: ${meanHp.toFixed(1)}`,
    `- Act II reach: ${total.act_ii}/2`, `- Act III reach: ${total.act_iii}/2`,
    "- Aggregate sims/s: 0.0", "- Parity: Not checked", `- \`${peerId}\`: 2`,
  ]) assert.ok(markdown.split("\n").includes(line), `Missing Markdown line ${line}`);

  await devtools.call("Browser.setDownloadBehavior", { behavior: "allow", downloadPath });
  await click(recovered, "export-json");
  const filename = join(downloadPath, `run-${shortExperiment(local.manifest.id)}.json`);
  const exported = await waitFor(async () => {
    try {
      return JSON.parse(await readFile(filename, "utf8"));
    } catch (error) {
      if (error.code !== "ENOENT") throw error;
    }
  }, "the browser downloads an experiment JSON file");
  assert.deepEqual(exported, {
    manifest: local.manifest, lifecycle: local.lifecycle, status: "Complete",
    aggregate: { ...total, win, meanHp, meanFloors: total.total_floors / total.count, chunksCompleted: 2, chunksTotal: 2, simsPerSec: 0 },
    perPeer: [{ peerId, chunks: 2 }], parity: { matchedChunks: null, mismatches: 0, status: "Not checked" },
    chunks: ordered(local.results),
  });

  assert.equal(await evaluate(recovered, `workerBoots === 0 &&
    !performance.getEntriesByType("resource").some(({ name }) => new URL(name).pathname.startsWith("/out/"))`), true);
  await evaluate(recovered, "window.allowReplayWorker = true");
  for (const [index, result] of ordered(local.results).entries()) {
    await evaluate(recovered, `document.querySelectorAll('button[aria-label^="Inspect seed"]')[${index}].click()`);
    assert.equal(await evaluate(recovered, 'document.querySelector("#inspector-seed").valueAsNumber'), 101 + index);
    await waitFor(() => evaluate(recovered, `(() => {
      const error = document.querySelector("#run-inspector [role=alert]");
      if (error) throw new Error(error.textContent);
      return document.querySelector("#inspector-verification")?.textContent === "Verified against chunk digest";
    })()`), "the inspector verifies the campaign seed");
    assert.equal(await evaluate(recovered, 'document.querySelector("#inspector-hp").textContent'),
      `${result.summary.hp}/10`);
    assert.equal(await evaluate(recovered, 'document.querySelector("#inspector-decisions").textContent'),
      String(result.summary.decisions));
    assert.equal(await evaluate(recovered, 'document.querySelector("#inspector-summary").dataset.outcome'),
      result.summary.wins ? "won" : result.summary.losses ? "lost" : "capped");
    assert.equal(await evaluate(recovered, 'document.querySelector("#inspector-acts").textContent'),
      String(1 + result.summary.act_ii + result.summary.act_iii));
    assert.equal(await evaluate(recovered, 'document.querySelector("#inspector-timeline").textContent.includes("Offered")'), true);
    await evaluate(recovered, 'document.querySelector("#inspector-timeline .combat-trace summary").click()');
    await waitFor(() => evaluate(recovered, `(() => {
      const turn = document.querySelector("#inspector-timeline .combat-turn");
      const actions = [...(turn?.querySelectorAll(".combat-actions li") ?? [])].map(({textContent}) => textContent);
      const playedCards = actions.some((action) => action.startsWith("Play "));
      return playedCards && (${index} !== 0 || (actions.includes("End Turn") &&
        turn.querySelector(".enemy-resources")?.textContent.includes("Block")));
    })()`), "the expanded combat shows the seed's turn log", 15_000);
    await evaluate(recovered, 'document.querySelector("#run-inspector button").click()');
    await waitFor(() => evaluate(recovered, '!document.querySelector("#run-inspector")'), "the inspector closes");
  }
  assert.equal(await evaluate(recovered, "window.workerBoots"), 1, "Both inspections reuse one Popcorn worker");

  await evaluate(recovered, `(async () => {
    const { ReplayWorker } = await import("/replay.mjs");
    const close = ReplayWorker.prototype.close;
    window.replayClosures = 0;
    ReplayWorker.prototype.close = function () {
      window.replayClosures++;
      return close.call(this);
    };
  })()`);
  await click(recovered, "show-settings");
  await click(recovered, "clear-local-cache");
  const [empty] = await until([recovered], "Settings confirms the cache was cleared",
    ([view]) => view.joined && view.localStorageStatus.startsWith("Browser cache cleared"));
  assert.equal(await evaluate(recovered, "window.replayClosures"), 1);
  assert.deepEqual(empty.experiments, []);
  assert.equal(empty.selectedId, undefined);
  await devtools.close(recovered);
  storageProbe.unavailableStatus = 404;
  const cleared = await devtools.open(recoveryUrl.href, undefined, mobile);
  const [afterClear] = await until([cleared], "room reconnects without cached records", ([view]) => view.joined);
  assert.equal(afterClear.experiments.length, 0);
  assert.equal(storageProbe.writeAttempts, 0, "No durable writes are attempted while the store returns 501");

  await launchCombatReference(devtools, cleared);
  const [queuedOffline] = await until([cleared], "admin launches while HTTP storage is unavailable",
    ([view]) => view.manifest && !view.busy);
  assert.notEqual(queuedOffline.manifest.id, withoutStorage.manifest.id);
  storageProbe.enabled = true;
  const index = new URL("/rooms/main/index", origin);
  index.searchParams.set("admin", defaultInvite.searchParams.get("admin"));
  await waitFor(async () => {
    const entries = await (await fetch(index)).json();
    return entries[`${queuedOffline.manifest.id}/manifest`];
  }, "the queued admin write reaches storage once it is available");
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
    ([view]) => view.joined && view.canSign && view.engineVersion === reference.manifest.engine_version);
  assert.equal(await evaluate(phone, "window.swarmStatus().publicKey"), initialPin);
  assert.equal(await evaluate(phone, 'document.querySelector("#debug")'), null);
  const chartPainted = `(() => {
    const canvas = document.querySelector("canvas");
    return canvas?.width > 0 && canvas?.height > 0 &&
      canvas.getContext("2d").getImageData(0, 0, canvas.width, canvas.height).data.some((value) => value !== 0);
  })()`;
  await waitFor(() => evaluate(phone, chartPainted), "the experiment Chart.js canvas paints");
  await click(phone, "show-workers");
  await waitFor(() => evaluate(phone, chartPainted), "the throughput Chart.js canvas paints");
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
  await click(phone, "invite");
  const invite = new URL(await evaluate(phone, "window.copiedText"));
  assert.equal(invite.pathname, "/");
  assert.deepEqual([...invite.searchParams.keys()].sort(), ["admin", "mode", "room", "signaling"]);
  assert.match(invite.searchParams.get("admin"), /^[0-9a-f]{64}$/);
  assert.equal(invite.hash, "");
  assert.equal(await evaluate(phone, "window.copiedText"), invite.href);
  await click(phone, "show-experiments");
  await launchCombatReference(devtools, phone);
  const [queued] = await until([phone], "signed manifest queued before workers connect", ([view]) =>
    view.manifest && view.activeWorkers === 0 && view.lifecycle.status === "active");
  assert.equal(queued.manifest.engine_version, reference.manifest.engine_version);
  await waitFor(() => evaluate(phone, '/^Queued/.test(document.querySelector("#lifecycle")?.textContent)'),
    "queued lifecycle renders");
  const workerSetup = `(${instrumentWorker.toString()})()`;
  const workerInvite = new URL(invite);
  workerInvite.searchParams.set("workers", "2");
  const first = await devtools.open(workerInvite.href, workerSetup);
  const second = await devtools.open(workerInvite.href, workerSetup);
  const tabs = [phone, first, second];
  await until(tabs, "phone and both compute peers in full mesh", ([view, a, b]) =>
    view.source === "live" && view.activeWorkers === 4 &&
    [a, b].every(({ connected, manifest, claimsIssued, recoveredChunks }) => connected === 2 &&
      manifest?.id === queued.manifest.id && claimsIssued > 0 && recoveredChunks.length === 0)).catch(async (error) => {
    const states = await reports(devtools, tabs);
    throw new Error(`${error.message}: ${JSON.stringify(states.map(({ experiments, ...report }) => report))}`, { cause: error });
  });
  assert.equal(await evaluate(first, 'document.querySelector("#launch, #pause, #cancel") === null'), true);

  // Send through negotiated DataChannels from the worker's page, including its own unrelated signing key.
  const candidate = { ...reference.manifest, id: "unauthorized" };
  delete candidate.type;
  delete candidate.protocol_version;
  await evaluate(first, `window.sendInvalidAdmin("manifest", ${JSON.stringify(candidate)})`);
  await until([phone, second], "unsigned and wrong-key publications rejected", (snapshots) =>
    snapshots.every((report) => report.rejected >= 2 && report.manifest?.id === queued.manifest.id));
  for (const tab of [phone, second]) {
    assert.equal(await evaluate(tab, "Promise.resolve(window.swarmStatus()).then(({ experiments }) => experiments.length)"), 1);
  }

  await Promise.all([first, second].map((tab) => evaluate(tab, "window.releaseChunks()")));
  const [running] = await until(tabs, "live partial progress and measured throughput", ([view, a, b]) =>
    view.manifest && view.results.length > 0 && view.results.length < 25 && view.simsPerSec > 0 &&
    view.compute.every((peer) => peer.slotSimsPerSec.some((value) => value > 0)) &&
    [a, b].every(({ manifest }) => manifest?.id === view.manifest.id));
  assert.equal(running.manifest.chunk_count, 32);
  assert.equal(running.runtime, "control_plane");
  assert.equal(running.workers, 0);
  for (const status of ["paused", "canceled"]) {
    const body = { manifest_id: running.manifest.id, status, revision: 1 };
    await evaluate(first, `window.sendInvalidAdmin("lifecycle", ${JSON.stringify(body)})`);
  }
  await until([phone, second], "unsigned and wrong-key lifecycle commands rejected", (snapshots) =>
    snapshots.every(({ rejected, lifecycle }) => rejected >= 6 &&
      lifecycle.status === "active" && lifecycle.revision === 0));

  await evaluate(phone, selectExperiment(running.manifest.id));
  await waitFor(() => evaluate(phone, 'document.querySelector("table[aria-label] tbody tr")?.cells.length === 7'),
    "experiment detail renders attributed chunk results");
  await click(phone, "show-experiments");

  await click(phone, "pause");
  const [, pausedA, pausedB] = await until(tabs, "signed pause applied", (views) =>
    views.every(({ lifecycle }) => lifecycle.status === "paused" && lifecycle.revision === 1));
  await delay(1500);
  const [pausedPhone, laterA, laterB] = await reports(devtools, tabs);
  assert.deepEqual([laterA.claimsIssued, laterB.claimsIssued], [pausedA.claimsIssued, pausedB.claimsIssued]);
  assert.ok(pausedPhone.results.length > 0 && pausedPhone.results.length < 32);

  await click(phone, "resume");
  await until(tabs, "signed resume applied", (views) =>
    views.every(({ lifecycle }) => lifecycle.status === "active" && lifecycle.revision === 2));
  const replay = await evaluate(phone, "window.signedCommands.find(({ status }) => status === 'paused')");
  assert.ok(replay.signature);
  await evaluate(first, `window.sendAsWorker(${JSON.stringify(replay)})`);
  const completed = await until(tabs, "32 results on each peer and all 32 durable", ([view, a, b]) =>
    view.durableChunks.length === 32 && [view, a, b].every(({ results }) => results.length === 32));
  for (const report of completed) {
    exactParity(report, reference);
    assert.equal(report.lifecycle.revision, 2);
  }
  assert.ok(completed.slice(1).every(({ locallyExecuted, matchedChunks }) => locallyExecuted > 0 && matchedChunks === 32));

  await launchCombatReference(devtools, phone);
  const [newRun] = await until(tabs, "second experiment running", ([view, a, b]) =>
    view.manifest?.id !== running.manifest.id && view.results.length > 0 && view.results.length < 25 &&
    [a, b].every((worker) => worker.results.some(({ manifest_id }) => manifest_id === running.manifest.id)));
  const progress = progressData([...newRun.experiments].reverse(), "combat", "wins");
  assert.deepEqual(progress.labels, [
    `#1 · ${shortExperiment(running.manifest.id)}`, `#2 · ${shortExperiment(newRun.manifest.id)}`,
  ]);
  assert.equal(progress.series.length, 1);
  assert.equal(progress.series[0].data[0], 100 * reference.results.reduce((sum, { wins }) => sum + wins, 0) / (32 * 64));
  const select = selectExperiment(newRun.manifest.id);
  await Promise.all([first, second].map((tab) =>
    waitFor(() => evaluate(tab, select), "worker opens the second experiment")));
  await click(phone, "cancel");
  const [, canceledA, canceledB] = await until(tabs, "signed cancel and durable partial results", (views) =>
    views[0].durableChunks.length > 0 &&
    views.every(({ lifecycle, manifest }) => lifecycle?.status === "canceled" &&
      lifecycle.revision === 1 && manifest.id === newRun.manifest.id));
  await delay(1500);
  const [, finalA, finalB] = await reports(devtools, tabs);
  assert.deepEqual([finalA.claimsIssued, finalB.claimsIssued], [canceledA.claimsIssued, canceledB.claimsIssued]);
  await Promise.all([first, second].map((tab) => devtools.close(tab)));

  const [disconnected] = await until([phone], "phone shows stale/store-only", ([view]) =>
    view.source === "stale/store-only" && view.activeWorkers === 0 && view.durableChunks.length > 0);
  assert.ok(disconnected.durableChunks.length < 32);
  assert.equal(await evaluate(phone, `workerBoots === 0 &&
    !performance.getEntriesByType("resource").some(({ name }) => new URL(name).pathname.startsWith("/out/"))`), true);
  await devtools.close(phone);
  invite.pathname = "/control.html";
  invite.searchParams.delete("mode");
  const { browserContextId } = await devtools.call("Target.createBrowserContext");
  const reader = await devtools.open(invite.href, undefined, { ...mobile, browserContextId });
  await waitFor(() => evaluate(reader, select), "fresh PWA restores the canceled manifest");
  const [restored] = await until([reader], "fresh observer reads canceled run from store", ([view]) =>
    view.joined && view.connected === 0 && view.lifecycle?.status === "canceled" && view.durableChunks.length > 0);
  assert.equal(restored.source, "stale/store-only");
  assert.equal(restored.canSign, false);
  assert.ok(restored.durableChunks.length >= disconnected.durableChunks.length && restored.durableChunks.length < 32);
  assert.equal(restored.results.length, restored.durableChunks.length);
  await waitFor(() => evaluate(reader, `document.querySelectorAll("table tbody tr").length === ${restored.results.length}`),
    "restored results render");
  await click(reader, "show-experiments");
  assert.equal(await evaluate(reader, 'document.querySelector("#source").textContent'), "Stale / store-only");
  assert.equal(await evaluate(reader, '["launch", "pause", "resume", "cancel"].every(id => document.getElementById(id)?.disabled ?? true)'), true);

  assert.equal(await evaluate(reader, `(async () => {
    await navigator.serviceWorker.ready;
    const manifest = await (await fetch("./manifest.webmanifest")).json();
    return manifest.display === "standalone" && manifest.icons.length === 2 &&
      document.documentElement.scrollWidth <= innerWidth && workerBoots === 0 &&
      !performance.getEntriesByType("resource").some(({ name }) => new URL(name).pathname.startsWith("/out/"));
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
  await devtools.call("Target.disposeBrowserContext", { browserContextId });

  const contributor = await devtools.open(`${origin}/?room=contributor`);
  await until([contributor], "contributor starts as a zero-worker admin", ([view]) =>
    view.joined && view.canSign && view.workers === 0);
  storageProbe.enabled = false;
  storageProbe.unavailableStatus = 501;
  await until([contributor], "the contributor detects that remote storage is unavailable",
    ([view]) => !view.storageEnabled);
  await click(contributor, "new-experiment");
  assert.deepEqual(await evaluate(contributor, `["rounds", "runs", "simulations", "starting"].map(id =>
    document.getElementById(id).value)`), ["3", "32", "4", "fresh"]);
  await evaluate(contributor, `document.querySelector("#runs").value = 1;
    document.querySelector("#rounds").value = 1`);
  await click(contributor, "launch");
  const [tactical] = await until([contributor], "default Tactical experiment queues", ([view]) => view.manifest && view.workers === 0);
  assert.match(tactical.manifest.model_revision, /^[0-9a-f]{64}$/);
  assert.equal(tactical.manifest.round, 1);
  assert.equal(tactical.manifest.simulations, 4);
  assert.equal(tactical.manifest.workload, "tactical_self_play");
  await click(contributor, "show-contribute");
  const noWasm = `!performance.getEntriesByType("resource").some(({ name }) =>
    new URL(name).pathname.startsWith("/out/"))`;
  assert.equal(await evaluate(contributor, noWasm), true);
  await evaluate(contributor, `(${holdLearnedChunk.toString()})()`);
  await selectOption(contributor, "worker-count", "2");
  await click(contributor, "start-contributing");
  await waitFor(() => evaluate(contributor, "window.learnedChunkHeld"), "the running chunk holds its first lease");
  const previousClaims = await evaluate(contributor, "swarmStatus().claimsIssued");
  assert.deepEqual(await evaluate(contributor, "window.resumeLeaseTimer()"), {
    expired: true, renewed: true, claimsIssued: previousClaims + 1,
  });
  await evaluate(contributor, "window.releaseLearnedChunk()");
  await until([contributor], "local compute completes the queued chunk", ([view]) =>
    view.joined && view.workers === 2 && view.results.length === 1 && view.locallyExecuted === 1);
  assert.equal(await evaluate(contributor, noWasm), false);
  await click(contributor, "stop-contributing");
  await until([contributor], "stopping returns to control and preserves the result", ([view]) =>
    view.joined && view.canSign && view.runtime === "control_plane" && view.workers === 0 && view.results.length === 1);
  await click(contributor, "show-experiments");
  await waitFor(() => evaluate(contributor, selectExperiment(tactical.manifest.id)), "contributor opens the Tactical run");
  await waitFor(() => evaluate(contributor, `Boolean(document.querySelector('button[aria-label="Inspect seed 101"]'))`),
    "inspect action renders");
  await evaluate(contributor, `document.querySelector('button[aria-label="Inspect seed 101"]').click()`);
  await waitFor(() => evaluate(contributor, `(() => {
    const error = document.querySelector("#run-inspector [role=alert]");
    if (error) throw new Error(error.textContent);
    return document.querySelector("#inspector-verification")?.textContent === "Replayed from recorded actions";
  })()`), "the inspector replays the locally stored Tactical experience", 60_000);
  await evaluate(contributor, 'document.querySelector("#run-inspector button").click()');
  await until([contributor], "Tactical training finishes with remote storage unavailable",
    ([view]) => !view.storageEnabled && view.experiments[0].training && view.durableChunks.length === 0);
  await devtools.close(contributor);
  storageProbe.enabled = true;
  const enabled = await devtools.open(`${origin}/?room=contributor`);
  const [learned] = await until([enabled], "a new session detects durable storage while Tactical stays peer-only",
    ([view]) => view.storageEnabled && view.experiments[0]?.training && view.durableChunks.length === 0);
  assert.equal(learned.learnedModels.length, 1);
  const contributorKeys = async () => (await cacheKeys(enabled))
    .map((keys) => keys.filter(([room]) => room === "contributor"));
  assert.ok((await contributorKeys()).every((keys) => keys.length > 0));
  await click(enabled, "show-settings");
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
    nativeParity: "32/32 on both workers and the phone", canceledAtDurableChunks: restored.durableChunks.length,
    defaultRoom: "main", workersAtLaunch: queued.activeWorkers, freshObserver: restored.source, controlWorkerBoots: 0,
    indexedDbRecoveredAndSynced: local.results.length, exportedChunks: exported.chunks.length,
    verifiedSeedReplays: 2,
  }, null, 2));
}

const files = await loadSwarmAssets(options["skip-build"]);

const reference = JSON.parse(files.get("/swarm-reference.json").raw);
const directory = await mkdtemp(join(tmpdir(), "spire-control-store-"));
const durable = localDurability(directory);
const storageProbe = { enabled: false, unavailableStatus: 501, writeAttempts: 0 };
let service;
try {
  service = await serve(files, {
    attach: attachRelay,
    handleRequest(request, response) {
      if (storageProbe.enabled) return durable(request, response);
      if (!durabilityPath(new URL(request.url, "http://localhost").pathname)) return false;
      if (request.method === "PUT") storageProbe.writeAttempts++;
      response.writeHead(storageProbe.unavailableStatus).end("Durability disabled");
      return true;
    },
  });
  await withChrome(options.chrome, (devtools, browser) =>
    exercise(devtools, browser, service.origin, reference, storageProbe, directory));
} finally {
  if (service) {
    for (const socket of service.relay.clients) socket.terminate();
    service.relay.close();
    service.server.closeAllConnections();
    service.server.close();
  }
  await rm(directory, { recursive: true, force: true });
}
