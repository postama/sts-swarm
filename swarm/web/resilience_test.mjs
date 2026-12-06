import assert from "node:assert/strict";
import { mkdtemp, rm } from "node:fs/promises";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { parseArgs } from "node:util";
import { attachRelay } from "../signaling/local.mjs";
import { localDurability } from "../signaling/storage_local.mjs";
import { launchCombatReference, openAdmin, reports, waitFor, withChrome } from "./chrome.mjs";
import { loadSwarmAssets, serve } from "./hosting.mjs";

const { values: options } = parseArgs({
  options: {
    headless: { type: "boolean" },
    "skip-build": { type: "boolean" },
    chrome: { type: "string" },
  },
});
if (!options.headless) throw new Error("Run with --headless");

async function injectFault(holdCount) {
  // Hold the real WASM call after the scheduler has reserved its lease.
  const { WorkerPool } = await import("./worker_pool.mjs");
  const { promise, resolve } = Promise.withResolvers();
  const run = WorkerPool.prototype.run;
  window.heldStarts = [];
  window.releaseChunks = resolve;
  WorkerPool.prototype.run = async function (slot, kind, start, count) {
    if (window.heldStarts.length < holdCount) {
      window.heldStarts.push(start);
      await promise;
    }
    return run.call(this, slot, kind, start, count);
  };

  const Connection = window.RTCPeerConnection;
  const connections = [];
  window.RTCPeerConnection = class extends Connection {
    constructor(...args) {
      super(...args);
      connections.push(this);
    }
  };
  window.dropLink = () => {
    const connection = connections.find((peer) => peer.connectionState === "connected");
    if (!connection) throw new Error("No active link to drop");
    connection.close();
  };
}

function exactParity(snapshots, reference) {
  const { manifest, results } = reference;
  for (const report of snapshots) {
    for (const [key, value] of Object.entries(manifest)) {
      if (key !== "id") assert.equal(report.manifest[key], value);
    }
    assert.equal(report.matchedChunks, 32);
    assert.equal(report.mismatches, 0);
    assert.deepEqual(report.results
      .map(({ chunk_index, digest, summary }) => [chunk_index, { ...summary, digest }])
      .sort(([left], [right]) => left - right), results.map((result, index) => [index, result]));
  }
}

async function inRoom(devtools, origin, name, run) {
  const { tab: admin, workerUrl } = await openAdmin(devtools, origin, name);
  const invite = new URL(workerUrl);
  invite.searchParams.set("workers", "2");
  const live = new Set([admin]);
  const contexts = [];
  const open = async (holdCount = 0, isolated = false) => {
    const { browserContextId } = isolated ? await devtools.call("Target.createBrowserContext") : {};
    if (browserContextId) contexts.push(browserContextId);
    const tab = await devtools.open(invite.href, `(${injectFault.toString()})(${holdCount})`, { browserContextId });
    live.add(tab);
    return tab;
  };
  const close = async (tab) => {
    assert.equal((await devtools.close(tab)).success, true);
    live.delete(tab);
  };
  const evaluate = (tab, expression) => devtools.evaluate(tab.sessionId, expression);
  const click = (tab, id) => id === "launch" ? launchCombatReference(devtools, tab) :
    evaluate(tab, `document.getElementById("${id}").click()`);
  const until = (tabs, label, condition, timeout) => waitFor(async () => {
    const snapshots = await reports(devtools, tabs);
    return condition(snapshots) ? snapshots : null;
  }, `${name}: ${label}`, timeout);
  const mesh = async (tabs) => {
    const [, ...workers] = await until([admin, ...tabs], "full mesh", ([control, ...snapshots]) =>
      control.activeWorkers === tabs.length * 2 &&
      snapshots.every(({ joined, connected }) => joined && connected === tabs.length)).catch(async (error) => {
      const states = await reports(devtools, [admin, ...tabs]);
      throw new Error(`${error.message}: ${JSON.stringify(states.map(({ experiments, ...report }) => report))}`, { cause: error });
    });
    return workers;
  };

  try {
    return await run({ open, close, evaluate, click, until, mesh, admin, manifestAdmin: invite.searchParams.get("admin") });
  } finally {
    await Promise.allSettled([...live].map(close));
    await Promise.allSettled(contexts.map((browserContextId) =>
      devtools.call("Target.disposeBrowserContext", { browserContextId })));
  }
}

async function originatorLoss(devtools, origin, reference) {
  return inRoom(devtools, origin, "originator-loss", async ({ open, close, click, until, mesh, admin }) => {
    const a = await open(2);
    const b = await open();
    const c = await open();
    const [originator] = await mesh([a, b, c]);
    await click(admin, "launch");
    const survivors = [b, c];
    const midRun = await until(survivors, "both survivors see A's leases and have partial results", (snapshots) =>
      snapshots.every((report) => report.results.length >= 2 && !report.done &&
        report.leases.filter(({ peer_id }) => peer_id === originator.peerId).length === 2));
    const orphaned = midRun[0].leases.filter(({ peer_id }) => peer_id === originator.peerId);
    await Promise.all([close(a), close(admin)]);
    const completed = await until(survivors, "survivors finish the manifest", (snapshots) =>
      snapshots.every(({ connected, done }) => connected === 1 && done));
    exactParity(completed, reference);
    for (const { chunk_index, expires_at } of orphaned) {
      assert.ok(Date.now() >= expires_at, "A's lease expired before completion");
      assert.ok(completed.some(({ executedChunks }) => executedChunks.includes(chunk_index)),
        `A survivor reclaimed leased chunk ${chunk_index}`);
    }
    assert.ok(completed.every(({ locallyExecuted, storageEnabled }) => locallyExecuted > 0 && !storageEnabled));
    return { closedAfter: midRun[0].results.length, reclaimed: orphaned.map(({ chunk_index }) => chunk_index),
      survivors: completed.length, parity: "32/32 on each survivor" };
  });
}

async function reconnectAndReplay(devtools, origin, reference) {
  return inRoom(devtools, origin, "reconnect", async ({ open, close, evaluate, click, until, mesh, admin }) => {
    const a = await open();
    const b = await open(1);
    const [, worker] = await mesh([a, b]);
    await click(admin, "launch");
    const initial = await until([a], "partial results and B's stalled lease", ([report]) =>
      report.results.length >= 2 && !report.done && report.leases.some(({ peer_id }) => peer_id === worker.peerId));
    const lease = initial[0].leases.find(({ peer_id }) => peer_id === worker.peerId);
    const [heldStart] = await evaluate(b, "window.heldStarts");
    const heldIndex = (heldStart - reference.manifest.start_seed) / reference.manifest.chunk_size;
    assert.equal(lease.chunk_index, heldIndex);

    const c = await open(0, true);
    const afterJoin = await mesh([a, b, c]);
    const late = afterJoin[2];
    assert.ok(late.results.length >= 2 && !late.done, "Late tab restored partial peer state mid-run");
    assert.equal(late.recoveredChunks.length, 0);
    assert.ok(afterJoin[0].sync.sentResults + afterJoin[1].sync.sentResults >= 2);

    // Keep the stalled chunk unclaimed while peers renegotiate or reopen.
    await click(admin, "pause");
    await until([a, b, c], "pause replicates", (snapshots) =>
      snapshots.every(({ lifecycle }) => lifecycle?.status === "paused" && lifecycle.revision === 1));

    // Keep C's memory while dropping an actual RTC connection and negotiating it again.
    await evaluate(c, "window.dropLink()");
    await until([a, b, c], "C's connection resynchronizes with retained state", (snapshots) =>
      snapshots.every(({ connected }) => connected === 3) && snapshots[2].sync.requests > late.sync.requests);

    await close(a);
    const replacement = await open(0, true);
    const tabs = [b, c, replacement];
    const returned = await mesh(tabs);
    assert.ok(returned[2].results.length >= 2 && !returned[2].done);
    assert.equal(returned[2].recoveredChunks.length, 0);
    assert.equal(returned[2].lifecycle.status, "paused");
    assert.equal(returned[2].locallyExecuted, 0);
    await click(admin, "resume");
    await until(tabs, "resume replicates", (snapshots) =>
      snapshots.every(({ lifecycle }) => lifecycle?.status === "active" && lifecycle.revision === 2));

    const completed = await until(tabs, "another tab reclaims B's chunk", (snapshots) =>
      snapshots.every(({ done }) => done) &&
      snapshots.slice(1).some(({ executedChunks }) => executedChunks.includes(heldIndex)));
    exactParity(completed, reference);

    await evaluate(b, "window.releaseChunks()");
    const replayed = await until(tabs, "real duplicate executes and arrives on all channels", (snapshots) =>
      snapshots[0].executedChunks.includes(heldIndex) &&
      snapshots.every(({ duplicates }, index) => duplicates > completed[index].duplicates));
    exactParity(replayed, reference);
    return { lateJoinChunks: late.results.length, returningTabChunks: returned[2].results.length,
      duplicateChunk: heldIndex, peers: replayed.length, parity: "32/32 on each peer" };
  });
}

async function recoverAllTabs(devtools, origin, reference) {
  return inRoom(devtools, origin, "durability", async ({ open, close, click, until, mesh, admin, manifestAdmin }) => {
    const a = await open();
    const b = await open();
    await mesh([a, b]);
    await click(admin, "launch");

    const [partial] = await until([a, b], "durable chunks exist mid-run", (snapshots) =>
      snapshots.every((report) => report.durableManifest && report.durableChunks.length >= 4 && !report.done));
    await Promise.all([close(a), close(b), close(admin)]);
    const index = await (await fetch(`${origin}/rooms/durability/index?admin=${manifestAdmin}`)).json();
    const keys = Object.keys(index).filter((key) => key.includes("/chunks/"));
    assert.ok(keys.length >= partial.durableChunks.length && keys.length < 32);

    const fresh = await open(0, true);
    const [resumed] = await until([fresh], "fresh tab finishes and durably stores the remainder", ([report]) =>
      report.done && report.durableChunks.length === 32);
    exactParity([resumed], reference);
    assert.equal(resumed.connected, 0);
    assert.equal(resumed.sync.requests, 0);
    const restored = new Set(resumed.recoveredChunks);
    assert.ok(restored.size >= keys.length && restored.size < 32);
    assert.ok(keys.every((key) => restored.has(Number(key.split("/").at(-1)))));
    const remaining = reference.results.map((_, index) => index).filter((index) => !restored.has(index));
    assert.deepEqual([...resumed.executedChunks].sort((a, b) => a - b), remaining);
    return { restored: restored.size, executed: remaining.length, stored: resumed.durableChunks.length,
      parity: "32/32 on the fresh tab" };
  });
}

const files = await loadSwarmAssets(options["skip-build"]);

const reference = JSON.parse(files.get("/swarm-reference.json").raw);
const directory = await mkdtemp(join(tmpdir(), "spire-resilience-store-"));
const durable = localDurability(directory);
let service;
try {
  service = await serve(files, {
    attach: attachRelay,
    handleRequest: (request, response) =>
      (/^\/blobs\//.test(request.url) || request.url.startsWith("/rooms/durability/index")) &&
      durable(request, response),
  });
  const { origin } = service;
  await withChrome(options.chrome, async (devtools, browser) => {
    console.log(`Resilience suite on ${browser.product}`);
    for (const [label, scenario] of [
      ["Originator loss", originatorLoss],
      ["Late join, reconnect, and duplicate execution", reconnectAndReplay],
      ["All-tab closure", recoverAllTabs],
    ]) {
      console.log(label, await scenario(devtools, origin, reference));
    }
  });
} finally {
  if (service) {
    const { server, relay } = service;
    for (const socket of relay.clients) socket.terminate();
    relay.close();
    server.closeAllConnections();
    server.close();
  }
  await rm(directory, { recursive: true, force: true });
}
