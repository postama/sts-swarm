import assert from "node:assert/strict";
import { writeFile } from "node:fs/promises";
import { join } from "node:path";
import { parseArgs } from "node:util";
import { resolve } from "node:path";
import { localDurability } from "../signaling/storage_local.mjs";
import { attachRelay } from "../signaling/local.mjs";
import { openAdmin, reports, waitFor, withChrome } from "./chrome.mjs";
import { controlAssets, loadAssets, mix, serve, tacticalAssets } from "./hosting.mjs";

const { values: options } = parseArgs({
  options: {
    headless: { type: "boolean" },
    "skip-build": { type: "boolean" },
    chrome: { type: "string" },
    host: { type: "string", default: "127.0.0.1" },
    port: { type: "string", default: "0" },
  },
});

// Replay the identical immutable result.
function replayFirstResult() {
  const send = RTCDataChannel.prototype.send;
  let replayed = false;
  RTCDataChannel.prototype.send = function (text) {
    send.call(this, text);
    const message = JSON.parse(text);
    if (!replayed && message.type === "result") {
      replayed = true;
      send.call(this, text);
    }
  };
}

async function measure(devtools, origin, tabCount, reference) {
  const tabs = [];
  const { tab: admin, workerUrl } = await openAdmin(devtools, origin, `benchmark-${tabCount}`);
  try {
    for (let index = 0; index < tabCount; index++) {
      tabs.push(await devtools.open(workerUrl, tabCount === 2 ? `(${replayFirstResult.toString()})()` : undefined));
    }
    let ready;
    try {
      await waitFor(async () => {
        const [control, ...workers] = await reports(devtools, [admin, ...tabs]);
        ready = workers;
        return control.activeWorkers === tabCount * 2 &&
          ready.every(({ joined, connected }) => joined && connected === tabCount);
      }, `${tabCount} ready tab(s)`, 45_000);
    } catch (error) {
      throw new Error(`${error.message}: ${JSON.stringify(ready)}`, { cause: error });
    }

    await devtools.evaluate(admin.sessionId, 'document.querySelector("#launch").click()');
    const completed = await waitFor(async () => {
      const snapshots = await reports(devtools, tabs);
      return snapshots.every(({ done }) => done) ? snapshots : null;
    }, `${tabCount}-tab manifest completion`);

    const { manifest, results } = reference;
    for (const report of completed) {
      for (const [key, value] of Object.entries(manifest)) {
        if (key !== "id") assert.equal(report.manifest[key], value);
      }
      assert.equal(report.results.length, manifest.chunk_count);
      assert.equal(new Set(report.results.map((result) => result.chunk_index)).size, manifest.chunk_count);
      assert.equal(report.matchedChunks, manifest.chunk_count);
      assert.equal(report.mismatches, 0);
      assert.ok(report.locallyExecuted > 0, "Every tab must execute chunks");
      assert.ok(report.byPeer[report.peerId] > 0, "Every tab must contribute accepted chunks");
      assert.equal(report.paths.length, tabCount);
      for (const path of report.paths) {
        assert.equal(path.local, "host");
        assert.equal(path.remote, "host");
      }
      if (tabCount === 2) assert.ok(report.duplicates >= 1, "The replay must reach each tab");
      for (const { chunk_index, digest, summary } of report.results) {
        assert.deepEqual({ ...summary, digest }, results[chunk_index], `Native parity for chunk ${chunk_index}`);
      }
    }

    return {
      tabs: tabCount, workers: tabCount * 2, seconds: completed[0].seconds,
      simsPerSec: completed[0].simsPerSec, matchedChunks: manifest.chunk_count,
      mismatches: 0, duplicateCorruption: 0, peers: completed.map(({ results: _results, ...peer }) => peer),
    };
  } finally {
    await Promise.allSettled([admin, ...tabs].map((tab) => devtools.close(tab)));
  }
}

if (!options["skip-build"]) {
  mix("popcorn.cook", "--out-dir", "web/out");
  mix("spire_swarm.reference", "web/swarm-reference.json");
}

const files = await loadAssets([
  "swarm.html", "swarm.mjs", "rtc_room.mjs", "worker_pool.mjs", "protocol.mjs", "durable_room.mjs", "swarm-reference.json", ...new Set([...controlAssets, ...tacticalAssets]),
], "swarm.html");
const { server, origin, relay } = await serve(files, {
  host: options.host, port: Number(options.port), attach: attachRelay,
  handleRequest: options.headless ? undefined : localDurability(resolve(process.env.SWARM_STORE_DIR ??
    join(import.meta.dirname, "../.swarm-store"))),
});
console.log(`Swarm control available at ${origin}/control.html`);

if (options.headless) {
  try {
    const reference = JSON.parse(files.get("/swarm-reference.json").raw);
    const report = await withChrome(options.chrome, async (devtools, browser) => {
      const solo = await measure(devtools, origin, 1, reference);
      const paired = await measure(devtools, origin, 2, reference);
      return { browser, manifest: reference.manifest, solo, paired, gain: paired.simsPerSec / solo.simsPerSec };
    });
    await writeFile(join(import.meta.dirname, "swarm-report.json"), JSON.stringify(report, null, 2) + "\n");
    console.table([report.solo, report.paired].map((row) => ({
      tabs: row.tabs, workers: row.workers, seconds: row.seconds.toFixed(2),
      simsSec: row.simsPerSec.toFixed(2), nativeMatches: row.matchedChunks,
      mismatches: row.mismatches, duplicateCorruption: row.duplicateCorruption,
      acceptedPerTab: row.peers.map(({ byPeer, peerId }) => byPeer[peerId]).join(" + "),
    })));
    console.log(`Two-tab throughput: ${report.gain.toFixed(2)}× (${((report.gain - 1) * 100).toFixed(1)}%)`);
  } finally {
    for (const socket of relay.clients) socket.terminate();
    relay.close();
    server.closeAllConnections();
    server.close();
  }
}
