import { spawn } from "node:child_process";
import { once } from "node:events";
import { mkdtemp, readFile, rm } from "node:fs/promises";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { setTimeout as delay } from "node:timers/promises";

export async function waitFor(read, label, timeout = 120_000) {
  const deadline = Date.now() + timeout;
  while (Date.now() < deadline) {
    const value = await read();
    if (value) return value;
    await delay(100);
  }
  throw new Error(`Timed out waiting for ${label}`);
}

export function mountAlternateEngine(files, engineVersion, alternateVersion, { shimStatus = true } = {}) {
  const prefix = `/engine/${engineVersion}/`;
  const alternatePrefix = `/engine/${alternateVersion}/`;
  for (const [path, asset] of [...files]) {
    if (!path.startsWith(prefix)) continue;
    const alternatePath = `${alternatePrefix}${path.slice(prefix.length)}`;
    if (shimStatus && alternatePath.endsWith("/control_vm.mjs")) {
      const source = asset.raw.toString("utf8");
      const anchor = "status = await vm.call(controlTarget, atom(\"status\"), { timeoutMs: 10_000 });";
      if (!source.includes(anchor)) throw new Error(`Could not locate status check in ${path}`);
      files.set(alternatePath, {
        ...asset,
        raw: Buffer.from(source.replace(anchor,
          `${anchor}\n      status = { ...status, engine_version: ${JSON.stringify(alternateVersion)} };`)),
      });
    } else {
      files.set(alternatePath, asset);
    }
  }
}

export function inspectorPlayback(evaluate, tab, selector, modelRevision) {
  return evaluate(tab, `(async () => {
    const calls = [];
    let workerMs = 0;
    let modelReads = 0;
    const prevHook = globalThis.__spireRustEngineHook;
    const get = IDBObjectStore.prototype.get;
    globalThis.__spireRustEngineHook = (name, ms) => {
      calls.push(name);
      workerMs += ms;
    };
    IDBObjectStore.prototype.get = function (key) {
      if (Array.isArray(key) && key.at(-1) === ${JSON.stringify(modelRevision)}) modelReads++;
      return get.call(this, key);
    };
    const start = performance.now();
    const observed = Promise.withResolvers();
    const observer = new MutationObserver(() => {
      const error = document.querySelector("#run-inspector [role=alert]");
      if (error) observed.reject(new Error(error.textContent));
      const verification = document.querySelector("#inspector-verification");
      if (verification) observed.resolve(verification.textContent);
    });
    const timeout = setTimeout(() => observed.reject(new Error("Inspector playback did not finish")), 60_000);
    try {
      observer.observe(document.body, { childList: true, characterData: true, subtree: true });
      const selectorIsRestart = ${JSON.stringify(selector)} === "#inspector-replay";
      document.querySelector(${JSON.stringify(selector)}).click();
      if (selectorIsRestart) await Promise.resolve();
      const verification = selectorIsRestart ? document.querySelector("#inspector-verification").textContent : await observed.promise;
      return { verification, elapsed: performance.now() - start, workerMs, calls, modelReads };
    } finally {
      clearTimeout(timeout);
      observer.disconnect();
      globalThis.__spireRustEngineHook = prevHook;
      IDBObjectStore.prototype.get = get;
    }
  })()`);
}

export function mobileInspectorLayout(evaluate, tab) {
  return evaluate(tab, `(async () => {
    const inspector = document.querySelector("#run-inspector");
    const bounds = inspector.getBoundingClientRect();
    const toggle = inspector.querySelector(".summary-toggle");
    toggle.click();
    await Promise.resolve();
    const drawer = inspector.querySelector("#replay-drawer");
    return {
      viewport: [window.innerWidth, window.innerHeight],
      bounds: [bounds.x, bounds.y, bounds.width, bounds.height],
      overflow: Math.max(inspector.scrollWidth, document.documentElement.scrollWidth) > bounds.width,
      deckVisible: !drawer.hidden && drawer.querySelector('ul[aria-label="Final deck"]').getBoundingClientRect().height > 0,
      controlsVisible: inspector.querySelector("footer").getBoundingClientRect().bottom <= window.innerHeight,
    };
  })()`);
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

  async open(url, beforeJoin, { init, mobile, browserContextId } = {}) {
    const { targetId } = await this.call("Target.createTarget", { url: "about:blank", browserContextId });
    const { sessionId } = await this.call("Target.attachToTarget", { targetId, flatten: true });
    if (init) {
      await this.call("Page.enable", {}, sessionId);
      await this.call("Page.addScriptToEvaluateOnNewDocument", { source: init }, sessionId);
    }
    if (mobile) await this.setMobileViewport({ sessionId }, true);
    if (beforeJoin) {
      const manual = new URL(url);
      manual.searchParams.set("manual", "1");
      url = manual.href;
    }
    await this.call("Page.navigate", { url }, sessionId);
    await waitFor(() => this.evaluate(sessionId, "Boolean(window.swarmStatus)"), "swarm page");
    if (beforeJoin) {
      await this.evaluate(sessionId, beforeJoin);
      await this.evaluate(sessionId, `(() => {
        const join = document.querySelector("#join");
        const invalid = [...join.form.elements].find((field) => field.validity && !field.validity.valid);
        if (invalid) throw new Error(invalid.id + ": " + invalid.validationMessage);
        join.click();
      })()`);
    }
    return { sessionId, targetId };
  }

  async setMobileViewport({ sessionId }, enabled) {
    if (enabled) {
      await this.call("Emulation.setDeviceMetricsOverride", {
        width: 390, height: 844, deviceScaleFactor: 3, mobile: true,
      }, sessionId);
    } else {
      await this.call("Emulation.clearDeviceMetricsOverride", {}, sessionId);
    }
    await this.call("Emulation.setTouchEmulationEnabled", { enabled }, sessionId);
  }

  close({ targetId }) {
    return this.call("Target.closeTarget", { targetId });
  }

  async evaluate(sessionId, expression) {
    const { result, exceptionDetails } = await this.call("Runtime.evaluate", {
      expression, awaitPromise: true, returnByValue: true,
    }, sessionId);
    if (exceptionDetails) throw new Error(result.description ?? exceptionDetails.text);
    return result.value;
  }
}

export async function reports(devtools, tabs) {
  const snapshots = await Promise.all(tabs.map(({ sessionId }) =>
    devtools.evaluate(sessionId, "window.swarmStatus()")));
  for (const snapshot of snapshots) {
    if (snapshot.error) throw new Error(`Tab ${snapshot.peerId}: ${snapshot.error}`);
  }
  return snapshots;
}

export async function withChrome(chromePath, run, { timeoutMs = 6 * 60_000 } = {}) {
  const executable = chromePath ?? process.env.CHROME_BIN ??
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
  const timeout = AbortSignal.timeout(timeoutMs);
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
        return run(devtools, browser);
      })(),
    ]);
  } finally {
    socket?.close();
    if (chrome.pid && chrome.exitCode === null) chrome.kill();
    await closed.catch(() => {});
    await rm(profile, { recursive: true, force: true });
  }
}

export async function openAdmin(devtools, origin, room) {
  const url = new URL("/control.html", origin);
  url.searchParams.set("room", room);
  const tab = await devtools.open(url.href, undefined, {
    init: `Object.defineProperty(navigator, "clipboard", {
      value: { writeText: async () => { throw new Error("Clipboard unavailable in harness"); } }
    })`,
  });
  try {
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
  } catch (error) {
    await devtools.close(tab);
    throw error;
  }
}

export async function launchCampaign(devtools, tab, runs, {
  simulations = 1, evalRuns = 0, rounds = 1, width = 8, heads = 1,
} = {}) {
  await waitFor(() => devtools.evaluate(tab.sessionId, `(() => {
    const launch = document.querySelector("#new-experiment:enabled");
    if (!launch) return false;
    launch.click();
    return true;
  })()`), "the new experiment button is ready");
  return devtools.evaluate(tab.sessionId, `(async () => {
    const fresh = document.querySelector('input[name="launch_mode"][value="fresh"]');
    if (!fresh.checked) {
      fresh.click();
      await Promise.resolve();
    }
    for (const [id, value] of Object.entries({
      runs: ${runs}, rounds: ${rounds}, simulations: ${simulations}, "eval-runs": ${evalRuns},
      width: ${width}, layers: 1, heads: ${heads},
    })) document.getElementById(id).value = value;
    document.querySelector("#launch").click();
  })()`);
}

export function selectExperiment(id) {
  return `(async () => {
    const wanted = ${JSON.stringify(id)};
    document.querySelector("#show-experiments").click();
    await Promise.resolve();
    const { experiments } = await window.swarmStatus();
    const manifest = experiments.find(({ manifest }) => manifest.id === wanted)?.manifest;
    if (!manifest) return false;
    const back = [...document.querySelectorAll("button")].find((button) => button.textContent.includes("All experiments"));
    if (back) {
      back.click();
      await Promise.resolve();
    }
    const ascension = document.getElementById("chart-ascension");
    if (!ascension) return false;
    if (ascension.value !== String(manifest.ascension)) {
      ascension.value = manifest.ascension;
      ascension.dispatchEvent(new Event("change", { bubbles: true }));
      await Promise.resolve();
    }
    const card = [...document.querySelectorAll("[data-experiment-series]")]
      .find(({ dataset }) => dataset.experimentSeries === manifest.series_id);
    const toggle = card?.querySelector("[aria-expanded]");
    if (toggle?.getAttribute("aria-expanded") === "false") {
      toggle.click();
      await Promise.resolve();
    }
    const row = [...card?.querySelectorAll("[data-experiment]") ?? []]
      .find(({ dataset }) => dataset.experiment === wanted);
    row?.click();
    return Boolean(row);
  })()`;
}
