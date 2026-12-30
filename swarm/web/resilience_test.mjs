import assert from "node:assert/strict";
import { parseArgs } from "node:util";
import { attachRelay } from "../signaling/local.mjs";
import { launchCampaign, openAdmin, reports, waitFor, withChrome } from "./chrome.mjs";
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
  const { TacticalExperience } = await import("/tactical_experience.mjs");
  const { promise, resolve } = Promise.withResolvers();
  const run = TacticalExperience.prototype.run;
  window.heldChunks = [];
  window.releaseChunks = resolve;
  window.sentResults = [];
  TacticalExperience.prototype.run = async function (slot, manifest, index, modelBytes) {
    if (window.heldChunks.length < holdCount) {
      window.heldChunks.push(index);
      await promise;
    }
    return run.call(this, slot, manifest, index, modelBytes);
  };

  const send = RTCDataChannel.prototype.send;
  const firstClaims = new Map();
  RTCDataChannel.prototype.send = function (text) {
    const message = JSON.parse(text);
    if (message.type === "result") window.sentResults.push(message);
    if (message.type === "claim" && window.heldChunks.includes(message.chunk_index) &&
        performance.now() - firstClaims.get(message.chunk_index) > 1000) return;
    if (message.type === "claim" && !firstClaims.has(message.chunk_index)) {
      firstClaims.set(message.chunk_index, performance.now());
    }
    return send.call(this, text);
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

function resultContents(report) {
  assert.equal(report.results.length, report.manifest.chunk_count);
  assert.equal(report.manifest.workload, "campaign_self_play");
  return report.results.map(({ chunk_index, digest, summary }) => [chunk_index, digest, summary])
    .sort(([a], [b]) => a - b);
}

function assertAgreement(reports, expected = resultContents(reports[0])) {
  for (const report of reports) assert.deepEqual(resultContents(report), expected);
}

async function inRoom(devtools, origin, name, run) {
  const { tab: admin, workerUrl } = await openAdmin(devtools, origin, name);
  const invite = new URL(workerUrl);
  invite.searchParams.set("workers", "2");
  const live = new Set([admin]);
  const { browserContextId: sharedWorkerContext } = await devtools.call("Target.createBrowserContext");
  const contexts = [sharedWorkerContext];
  const open = async (holdCount = 0, isolated = false) => {
    const { browserContextId } = isolated ? await devtools.call("Target.createBrowserContext") : { browserContextId: sharedWorkerContext };
    if (isolated) contexts.push(browserContextId);
    const tab = await devtools.open(invite.href, undefined, {
      browserContextId, init: `(${injectFault.toString()})(${holdCount})`,
    });
    live.add(tab);
    return tab;
  };
  const close = async (tab) => {
    assert.equal((await devtools.close(tab)).success, true);
    live.delete(tab);
  };
  const evaluate = (tab, expression) => devtools.evaluate(tab.sessionId, expression);
  const click = (tab, action) => action === "launch" ? launchCampaign(devtools, tab, 9) :
    waitFor(() => evaluate(tab, `(() => {
      const button = document.querySelector('[data-series-action="${action}"]:enabled');
      button?.click();
      return Boolean(button);
    })()`), `experiment can ${action}`);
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
    return await run({ open, close, evaluate, click, until, mesh, admin });
  } finally {
    await Promise.allSettled([...live].map(close));
    await Promise.allSettled(contexts.map((browserContextId) =>
      devtools.call("Target.disposeBrowserContext", { browserContextId })));
  }
}

async function originatorLoss(devtools, origin) {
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
    assertAgreement(completed);
    for (const { chunk_index, expires_at } of orphaned) {
      assert.ok(Date.now() >= expires_at, "A's lease expired before completion");
      assert.ok(completed.some(({ executedChunks }) => executedChunks.includes(chunk_index)),
        `A survivor reclaimed leased chunk ${chunk_index}`);
    }
    assert.ok(completed.every(({ locallyExecuted }) => locallyExecuted > 0));
    return { closedAfter: midRun[0].results.length, reclaimed: orphaned.map(({ chunk_index }) => chunk_index),
      survivors: completed.length, agreedChunks: completed[0].results.length };
  });
}

async function reconnectAndSuppressStaleResult(devtools, origin) {
  return inRoom(devtools, origin, "reconnect", async ({ open, close, evaluate, click, until, mesh, admin }) => {
    const a = await open();
    const b = await open(1);
    const [, worker] = await mesh([a, b]);
    await click(admin, "launch");
    const initial = await until([a], "partial results and B's stalled lease", ([report]) =>
      report.results.length >= 2 && !report.done && report.leases.some(({ peer_id }) => peer_id === worker.peerId));
    const lease = initial[0].leases.find(({ peer_id }) => peer_id === worker.peerId);
    const [heldIndex] = await evaluate(b, "window.heldChunks");
    assert.equal(lease.chunk_index, heldIndex);

    const c = await open(0, true);
    const afterJoin = await mesh([a, b, c]);
    const late = afterJoin[2];
    assert.ok(late.results.length >= 2 && !late.done, "Late tab restored partial peer state mid-run");
    assert.equal(late.locallyRecoveredChunks.length, 0);
    const [control] = await until([admin], "the control peer reports its sync inventory", ([report]) => report.connected === 3);
    assert.ok([control, ...afterJoin.slice(0, 2)].reduce((sent, report) => sent + report.sync.sentResults, 0) >= 2);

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
    assert.equal(returned[2].locallyRecoveredChunks.length, 0);
    assert.equal(returned[2].lifecycle.status, "paused");
    assert.equal(returned[2].locallyExecuted, 0);
    await click(admin, "resume");
    await until(tabs, "resume replicates", (snapshots) =>
      snapshots.every(({ lifecycle }) => lifecycle?.status === "active" && lifecycle.revision === 2));

    const completed = await until(tabs, "another tab reclaims B's chunk", (snapshots) =>
      snapshots.every(({ done }) => done) &&
      snapshots.slice(1).some(({ executedChunks }) => executedChunks.includes(heldIndex)));
    assertAgreement(completed);
    const winner = completed[0].results.find(({ chunk_index }) => chunk_index === heldIndex);
    const winnerTab = completed.findIndex(({ peerId }) => peerId === winner.peer_id);
    assert.ok(winnerTab > 0, "A surviving peer owns the reclaimed chunk");

    await evaluate(b, "window.releaseChunks()");
    const settled = await until(tabs, "B finishes its stale job and drains", ([report]) =>
      report.executedChunks.includes(heldIndex) && report.inFlightJobs === 0);
    // Sync also sends result frames, so check the sender's own announcements.
    const sentOwnResult = (tab, peerId) => evaluate(tab, `window.sentResults.some(({ manifest_id, chunk_index, peer_id }) =>
      manifest_id === ${JSON.stringify(winner.manifest_id)} && chunk_index === ${heldIndex} &&
      peer_id === ${JSON.stringify(peerId)})`);
    assert.ok(await sentOwnResult(tabs[winnerTab], winner.peer_id), "The reclaiming peer announced the result");
    assert.equal(await sentOwnResult(b, worker.peerId), false, "B suppresses the stale chunk's result broadcast");
    assertAgreement(settled, resultContents(completed[0]));
    for (const { results } of settled) {
      assert.deepEqual(results.find(({ chunk_index }) => chunk_index === heldIndex), winner);
    }
    return { lateJoinChunks: late.results.length, returningTabChunks: returned[2].results.length,
      suppressedChunk: heldIndex, peers: settled.length, agreedChunks: settled[0].results.length };
  });
}

async function recoverAllTabs(devtools, origin) {
  return inRoom(devtools, origin, "cache-recovery", async ({ open, close, click, until, mesh, admin }) => {
    const a = await open(2);
    const b = await open();
    await mesh([a, b]);
    await click(admin, "launch");

    const [partial] = await until([a], "partial experience replicated to the shared browser cache",
      ([report]) => report.results.length >= 4 && !report.done);
    await Promise.all([close(a), close(b), close(admin)]);
    const reopened = await open();
    const [resumed] = await until([reopened], "reopened browser finishes from its IndexedDB cache", ([report]) =>
      report.done && report.locallyRecoveredChunks.length >= partial.results.length);
    assert.equal(resumed.connected, 0);
    assert.equal(resumed.sync.requests, 0);
    const restored = new Set(resumed.locallyRecoveredChunks);
    assert.ok(restored.size < resumed.manifest.chunk_count);
    for (const result of partial.results) {
      assert.ok(restored.has(result.chunk_index));
      assert.deepEqual(resumed.results.find(({ chunk_index }) => chunk_index === result.chunk_index), result);
    }
    const remaining = Array.from({ length: resumed.manifest.chunk_count }, (_, index) => index)
      .filter((index) => !restored.has(index));
    assert.deepEqual([...resumed.executedChunks].sort((a, b) => a - b), remaining);
    return { restored: restored.size, executed: remaining.length };
  });
}

const files = await loadSwarmAssets(options["skip-build"]);

const service = await serve(files, { attach: attachRelay });
try {
  const { origin } = service;
  await withChrome(options.chrome, async (devtools, browser) => {
    console.log(`Resilience suite on ${browser.product}`);
    for (const [label, scenario] of [
      ["Originator loss", originatorLoss],
      ["Late join, reconnect, and stale result suppression", reconnectAndSuppressStaleResult],
      ["All-tab closure", recoverAllTabs],
    ]) {
      console.log(label, await scenario(devtools, origin));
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
}
