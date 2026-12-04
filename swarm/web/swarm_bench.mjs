import assert from "node:assert/strict";
import { spawn } from "node:child_process";
import { once } from "node:events";
import { mkdtemp, readFile, rm, writeFile } from "node:fs/promises";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { setTimeout as delay } from "node:timers/promises";
import { parseArgs } from "node:util";
import { resolve } from "node:path";
import { localDurability } from "../signaling/storage_local.mjs";
import { attachRelay } from "../signaling/local.mjs";
import { loadAssets, mix, serve } from "./hosting.mjs";

const { values: options } = parseArgs({
  options: {
    headless: { type: "boolean" },
    "skip-build": { type: "boolean" },
    chrome: { type: "string" },
    host: { type: "string", default: "127.0.0.1" },
    port: { type: "string", default: "0" },
  },
});

async function waitFor(read, label, timeout = 120_000) {
  const deadline = Date.now() + timeout;
  while (Date.now() < deadline) {
    const value = await read();
    if (value) return value;
    await delay(100);
  }
  throw new Error(`Timed out waiting for ${label}`);
}

class DevTools {
  #id = 0;
  #pending = new Map();

  constructor(socket) {
    this.socket = socket;
    socket.addEventListener("message", ({ data }) => {
      const reply = JSON.parse(data);
      const pending = this.#pending.get(reply.id);
      if (!pending) return;
      this.#pending.delete(reply.id);
      if (reply.error) pending.reject(new Error(reply.error.message));
      else pending.resolve(reply.result);
    });
    socket.addEventListener("close", () => {
      for (const pending of this.#pending.values()) pending.reject(new Error("DevTools disconnected"));
      this.#pending.clear();
    });
  }

  async call(method, params = {}, sessionId) {
    const id = ++this.#id;
    const deferred = Promise.withResolvers();
    this.#pending.set(id, deferred);
    try {
      this.socket.send(JSON.stringify({ id, method, params, sessionId }));
      return await deferred.promise;
    } finally {
      this.#pending.delete(id);
    }
  }

  async open(url, replay) {
    const { targetId } = await this.call("Target.createTarget", { url: "about:blank" });
    const { sessionId } = await this.call("Target.attachToTarget", { targetId, flatten: true });
    await this.call("Page.navigate", { url }, sessionId);
    await waitFor(() => this.evaluate(sessionId, "Boolean(window.swarmStatus)"), "swarm page");
    if (replay) await this.evaluate(sessionId, `(${replayFirstResult.toString()})()`);
    await this.evaluate(sessionId, 'document.querySelector("#join").click()');
    return { sessionId, targetId };
  }

  async evaluate(sessionId, expression) {
    const { result, exceptionDetails } = await this.call("Runtime.evaluate", {
      expression, awaitPromise: true, returnByValue: true,
    }, sessionId);
    if (exceptionDetails) throw new Error(result.description ?? exceptionDetails.text);
    return result.value;
  }
}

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

async function reports(devtools, tabs) {
  const snapshots = await Promise.all(tabs.map(({ sessionId }) =>
    devtools.evaluate(sessionId, "window.swarmStatus()")));
  for (const snapshot of snapshots) {
    if (snapshot.error) throw new Error(`Tab ${snapshot.peerId}: ${snapshot.error}`);
  }
  return snapshots;
}

async function measure(devtools, origin, tabCount, reference) {
  const tabs = [];
  try {
    for (let index = 0; index < tabCount; index++) {
      tabs.push(await devtools.open(`${origin}/swarm.html?room=benchmark-${tabCount}`, tabCount === 2));
    }
    let ready;
    try {
      await waitFor(async () => {
        ready = await reports(devtools, tabs);
        return ready.every(({ joined, connected }) => joined && connected === tabCount - 1);
      }, `${tabCount} ready tab(s)`, 45_000);
    } catch (error) {
      throw new Error(`${error.message}: ${JSON.stringify(ready)}`, { cause: error });
    }

    await devtools.evaluate(tabs[0].sessionId, 'document.querySelector("#launch").click()');
    const completed = await waitFor(async () => {
      const snapshots = await reports(devtools, tabs);
      return snapshots.every(({ done }) => done) ? snapshots : null;
    }, `${tabCount}-tab manifest completion`);

    const { manifest, results } = reference;
    for (const report of completed) {
      assert.deepEqual(report.manifest, manifest);
      assert.equal(report.results.length, manifest.chunk_count);
      assert.equal(new Set(report.results.map((result) => result.chunk_index)).size, manifest.chunk_count);
      assert.equal(report.matchedChunks, manifest.chunk_count);
      assert.equal(report.mismatches, 0);
      assert.ok(report.locallyExecuted > 0, "Every tab must execute chunks");
      assert.ok(report.byPeer[report.peerId] > 0, "Every tab must contribute accepted chunks");
      assert.equal(report.paths.length, tabCount - 1);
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
    await Promise.allSettled(tabs.map(({ targetId }) => devtools.call("Target.closeTarget", { targetId })));
  }
}

async function headless(origin, reference) {
  const executable = options.chrome ?? process.env.CHROME_BIN ??
    (process.platform === "darwin"
      ? "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome"
      : "chromium");
  const profile = await mkdtemp(join(tmpdir(), "spire-swarm-webrtc-"));
  const chrome = spawn(executable, [
    "--headless", `--user-data-dir=${profile}`, "--remote-debugging-port=0", "--no-first-run",
    "--disable-background-networking", "--disable-background-timer-throttling",
    "--disable-renderer-backgrounding", "--disable-backgrounding-occluded-windows",
    "--disable-component-update", "--disable-sync", "--log-level=3",
    // Keep the offline test independent of the host's multicast DNS service.
    "--allow-loopback-in-peer-connection", "--disable-features=WebRtcHideLocalIpsWithMdns",
    "about:blank",
  ], { stdio: ["ignore", "ignore", "inherit"] });
  const closed = once(chrome, "close");
  let socket;
  const timeout = AbortSignal.timeout(6 * 60_000);
  const aborted = once(timeout, "abort").then(() => { throw new Error("Headless swarm timed out"); });

  try {
    return await Promise.race([
      closed.then(([code]) => { throw new Error(`Chrome exited early (code ${code})`); }),
      aborted,
      (async () => {
        const endpoint = await waitFor(async () => {
          try {
            const contents = await readFile(join(profile, "DevToolsActivePort"), "utf8");
            const [port, path] = contents.trim().split("\n");
            return path && `ws://127.0.0.1:${port}${path}`;
          } catch (error) {
            if (error.code !== "ENOENT") throw error;
          }
        }, "Chrome DevTools", 15_000);
        socket = new WebSocket(endpoint);
        await once(socket, "open");
        const devtools = new DevTools(socket);
        const browser = await devtools.call("Browser.getVersion");
        const solo = await measure(devtools, origin, 1, reference);
        const paired = await measure(devtools, origin, 2, reference);
        return { browser, manifest: reference.manifest, solo, paired, gain: paired.simsPerSec / solo.simsPerSec };
      })(),
    ]);
  } finally {
    socket?.close();
    if (chrome.pid && chrome.exitCode === null) chrome.kill();
    await closed.catch(() => {});
    await rm(profile, { recursive: true, force: true });
  }
}

if (!options["skip-build"]) {
  mix("popcorn.cook", "--out-dir", "web/out");
  mix("spire_swarm.reference", "web/swarm-reference.json");
}

const files = await loadAssets([
  "swarm.html", "swarm.mjs", "rtc_room.mjs", "worker_pool.mjs", "protocol.mjs", "durable_room.mjs", "swarm-reference.json",
], "swarm.html");
const { server, origin, relay } = await serve(files, {
  host: options.host, port: Number(options.port), attach: attachRelay,
  handleRequest: options.headless ? undefined : localDurability(resolve(process.env.SWARM_STORE_DIR ??
    join(import.meta.dirname, "../.swarm-store"))),
});
console.log(`Swarm available at ${origin}/swarm.html`);

if (options.headless) {
  try {
    const report = await headless(origin, JSON.parse(files.get("/swarm-reference.json").raw));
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
