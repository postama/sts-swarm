import { spawn } from "node:child_process";
import { once } from "node:events";
import { mkdir } from "node:fs/promises";
import { setTimeout as delay } from "node:timers/promises";
import { resolveChromeExecutable, SpireError } from "./config.mjs";

class PipeDevTools {
  #id = 0;
  #pending = new Map();
  #eventListeners = new Set();
  #buffer = Buffer.alloc(0);
  #closed = false;
  #writePipe;
  #readPipe;

  constructor(writePipe, readPipe) {
    this.#writePipe = writePipe;
    this.#readPipe = readPipe;

    writePipe.on("error", () => {
      this.#failAll(new SpireError("BROWSER_UNAVAILABLE", "Chrome DevTools pipe closed."));
    });
    readPipe.on("error", () => {
      this.#failAll(new SpireError("BROWSER_UNAVAILABLE", "Chrome DevTools pipe closed."));
    });
    readPipe.on("close", () => {
      this.#failAll(new SpireError("BROWSER_UNAVAILABLE", "Chrome DevTools pipe closed."));
    });
    readPipe.on("data", (chunk) => {
      this.#onData(chunk);
    });
  }

  #onData(chunk) {
    this.#buffer = this.#buffer.length ? Buffer.concat([this.#buffer, chunk]) : Buffer.from(chunk);
    let nul = this.#buffer.indexOf(0);
    while (nul !== -1) {
      const frame = this.#buffer.subarray(0, nul).toString("utf8");
      this.#buffer = this.#buffer.subarray(nul + 1);
      if (frame.length > 0) {
        try {
          const reply = JSON.parse(frame);
          if (!reply.id && reply.method) {
            for (const listener of this.#eventListeners) {
              try { listener(reply); } catch {}
            }
          }
          const pending = reply.id ? this.#pending.get(reply.id) : null;
          if (pending) {
            this.#pending.delete(reply.id);
            clearTimeout(pending.timer);
            if (reply.error) {
              pending.reject(new SpireError("BROWSER_UNAVAILABLE", reply.error.message ?? "DevTools protocol error."));
            } else {
              pending.resolve(reply.result);
            }
          }
        } catch {
          // Ignore malformed event frames.
        }
      }
      nul = this.#buffer.indexOf(0);
    }
  }

  #failAll(error) {
    if (this.#closed) return;
    this.#closed = true;
    for (const pending of this.#pending.values()) {
      clearTimeout(pending.timer);
      pending.reject(error);
    }
    this.#pending.clear();
  }

  get closed() {
    return this.#closed;
  }

  onEvent(listener) {
    this.#eventListeners.add(listener);
    return () => { this.#eventListeners.delete(listener); };
  }

  call(method, params = {}, sessionId = undefined, { timeoutMs = 15_000 } = {}) {
    if (this.#closed) {
      return Promise.reject(new SpireError("BROWSER_UNAVAILABLE", "Chrome DevTools pipe is closed."));
    }
    const id = ++this.#id;
    const payload = sessionId ? { id, method, params, sessionId } : { id, method, params };
    const deferred = Promise.withResolvers();
    const timer = setTimeout(() => {
      this.#pending.delete(id);
      deferred.reject(new SpireError("BROWSER_TIMEOUT", `Browser operation timed out (${method}).`));
    }, timeoutMs);
    this.#pending.set(id, { ...deferred, timer });
    try {
      this.#writePipe.write(`${JSON.stringify(payload)}\0`);
    } catch {
      this.#pending.delete(id);
      clearTimeout(timer);
      deferred.reject(new SpireError("BROWSER_UNAVAILABLE", "Failed to write to Chrome DevTools pipe."));
    }
    return deferred.promise;
  }

  async evaluate(sessionId, expression, { timeoutMs = 20_000 } = {}) {
    const response = await this.call("Runtime.evaluate", {
      expression,
      awaitPromise: true,
      returnByValue: true,
    }, sessionId, { timeoutMs });
    if (response?.exceptionDetails) {
      const description = response.result?.description
        ?? response.exceptionDetails?.exception?.description
        ?? response.exceptionDetails?.text
        ?? "Browser script evaluation failed.";
      const message = String(description).replace(/^Error:\s*/, "").split("\n")[0];
      throw new Error(message);
    }
    return response?.result?.value;
  }

  async closeTarget(targetId) {
    if (!targetId || this.#closed) return;
    await this.call("Target.closeTarget", { targetId }, undefined, { timeoutMs: 5_000 }).catch(() => {});
  }

  destroy() {
    this.#failAll(new SpireError("BROWSER_UNAVAILABLE", "Chrome DevTools pipe closed."));
    try { this.#writePipe.end(); } catch {}
    try { this.#readPipe.destroy(); } catch {}
  }
}

export async function launchObserverChrome({ profileDir, chromePath, onExit } = {}) {
  await mkdir(profileDir, { recursive: true, mode: 0o700 });
  const executable = resolveChromeExecutable(chromePath);
  const args = [
    "--headless",
    `--user-data-dir=${profileDir}`,
    "--remote-debugging-pipe",
    "--no-first-run",
    "--disable-background-networking",
    "--disable-background-timer-throttling",
    "--disable-renderer-backgrounding",
    "--disable-backgrounding-occluded-windows",
    "--disable-component-update",
    "--disable-sync",
    "--log-level=3",
    "--allow-loopback-in-peer-connection",
    "--disable-features=WebRtcHideLocalIpsWithMdns",
    "about:blank",
  ];

  const child = spawn(executable, args, {
    stdio: ["ignore", "ignore", "ignore", "pipe", "pipe"],
  });

  const spawnError = new Promise((_, reject) => {
    child.once("error", (err) => {
      reject(new SpireError("BROWSER_UNAVAILABLE", `Failed to start Chrome (${err.code ?? err.message}).`));
    });
  });

  const exitPromise = once(child, "close").then(([code, signal]) => {
    onExit?.({ code, signal });
    return { code, signal };
  }).catch(() => ({ code: null, signal: null }));

  const devtools = new PipeDevTools(child.stdio[3], child.stdio[4]);

  try {
    await Promise.race([
      spawnError,
      exitPromise.then(({ code, signal }) => {
        throw new SpireError("BROWSER_UNAVAILABLE", `Chrome exited during startup (code=${code}, signal=${signal}).`);
      }),
      devtools.call("Browser.getVersion", {}, undefined, { timeoutMs: 15_000 }),
    ]);
  } catch (error) {
    devtools.destroy();
    if (child.pid && child.exitCode === null) {
      try { child.kill("SIGKILL"); } catch {}
    }
    await exitPromise;
    throw error;
  }

  let shuttingDown = false;
  async function shutdown({ gracefulMs = 4_000 } = {}) {
    if (shuttingDown) return exitPromise;
    shuttingDown = true;
    if (child.exitCode === null && !devtools.closed) {
      await devtools.call("Browser.close", {}, undefined, { timeoutMs: 2_000 }).catch(() => {});
    }
    devtools.destroy();
    if (child.pid && child.exitCode === null) {
      try { child.kill("SIGTERM"); } catch {}
      await Promise.race([exitPromise, delay(gracefulMs)]);
    }
    if (child.pid && child.exitCode === null) {
      try { child.kill("SIGKILL"); } catch {}
    }
    return await exitPromise;
  }

  async function openShellPage(origin, pagePath, globalName, label, { timeoutMs = 20_000, signal } = {}) {
    if (signal?.aborted) throw new SpireError("SHUTDOWN_IN_PROGRESS", `${label} startup was canceled.`);
    const { targetId } = await devtools.call("Target.createTarget", { url: "about:blank" });
    try {
      const { sessionId } = await devtools.call("Target.attachToTarget", { targetId, flatten: true });
      await devtools.call("Runtime.enable", {}, sessionId);
      await devtools.call("Runtime.addBinding", { name: "__spireWatchEvent" }, sessionId);
      await devtools.call("Page.enable", {}, sessionId);
      const nav = await devtools.call("Page.navigate", { url: `${origin}${pagePath}` }, sessionId, { timeoutMs });
      if (nav?.errorText) {
        throw new SpireError("NAVIGATION_FAILED", `Failed to load ${label.toLowerCase()} page (${nav.errorText}).`);
      }
      const deadline = Date.now() + timeoutMs;
      while (Date.now() < deadline) {
        if (signal?.aborted) throw new SpireError("SHUTDOWN_IN_PROGRESS", `${label} startup was canceled.`);
        if (devtools.closed) throw new SpireError("BROWSER_UNAVAILABLE", `Chrome disconnected while loading ${label.toLowerCase()} page.`);
        const state = await devtools.evaluate(sessionId, `({
          ready: Boolean(window.${globalName}),
          href: location.href,
          docState: document.readyState,
        })`, { timeoutMs: 5_000 }).catch(() => null);
        if (state?.ready) {
          if (!state.href.startsWith(`${origin}${pagePath}`)) {
            throw new SpireError("NAVIGATION_FAILED", `${label} page redirected outside ${pagePath}.`);
          }
          return { targetId, sessionId };
        }
        if (state?.href?.startsWith("chrome-error://")) {
          throw new SpireError("NAVIGATION_FAILED", `${label} page could not be reached.`);
        }
        await delay(50);
      }
      throw new SpireError("NAVIGATION_FAILED", `Timed out waiting for window.${globalName} on ${pagePath}.`);
    } catch (error) {
      await devtools.closeTarget(targetId);
      throw error;
    }
  }

  function openObserverPage(origin, opts = {}) {
    return openShellPage(origin, "/observer.html", "spireObserver", "Observer", opts);
  }

  function openControllerPage(origin, opts = {}) {
    return openShellPage(origin, "/controller.html", "spireController", "Controller", opts);
  }

  async function provisionOriginLocalStorage(origin, storageKey, storageValue, { timeoutMs = 15_000 } = {}) {
    const { targetId } = await devtools.call("Target.createTarget", { url: "about:blank" });
    let sessionId;
    let unsubscribe;
    try {
      ({ sessionId } = await devtools.call("Target.attachToTarget", { targetId, flatten: true }));
      const syntheticUrl = `${origin}/__spire_provision__`;
      await devtools.call("Fetch.enable", {
        patterns: [{ urlPattern: `${syntheticUrl}*`, requestStage: "Request" }],
      }, sessionId);
      unsubscribe = devtools.onEvent((event) => {
        if (event.method !== "Fetch.requestPaused" || event.sessionId !== sessionId) return;
        const requestId = event.params?.requestId;
        if (!requestId) return;
        void devtools.call("Fetch.fulfillRequest", {
          requestId,
          responseCode: 200,
          responseHeaders: [{ name: "Content-Type", value: "text/html; charset=utf-8" }],
          body: Buffer.from("<!doctype html><html><body>provision</body></html>").toString("base64"),
        }, sessionId).catch(() => {});
      });
      await devtools.call("Page.enable", {}, sessionId);
      const nav = await devtools.call("Page.navigate", { url: syntheticUrl }, sessionId, { timeoutMs });
      if (nav?.errorText) {
        throw new SpireError("PROVISION_FAILED", `Failed to open origin for offline provisioning (${nav.errorText}).`);
      }
      const deadline = Date.now() + timeoutMs;
      let ready = false;
      while (Date.now() < deadline) {
        const currentOrigin = await devtools.evaluate(sessionId, "location.origin", { timeoutMs: 3_000 }).catch(() => null);
        if (currentOrigin === origin) {
          ready = true;
          break;
        }
        await delay(40);
      }
      if (!ready) {
        throw new SpireError("PROVISION_FAILED", "Timed out waiting for origin context during offline provisioning.");
      }
      const verified = await devtools.evaluate(sessionId, `(() => {
        localStorage.setItem(${JSON.stringify(storageKey)}, ${JSON.stringify(storageValue)});
        return localStorage.getItem(${JSON.stringify(storageKey)}) === ${JSON.stringify(storageValue)};
      })()`, { timeoutMs: 5_000 });
      if (!verified) {
        throw new SpireError("PROVISION_FAILED", "Failed to verify provisioned key in profile localStorage.");
      }
      await devtools.call("Fetch.disable", {}, sessionId).catch(() => {});
    } finally {
      unsubscribe?.();
      await devtools.closeTarget(targetId);
    }
  }

  return {
    pid: child.pid,
    devtools,
    openObserverPage,
    openControllerPage,
    provisionOriginLocalStorage,
    shutdown,
    isAlive: () => child.exitCode === null && !devtools.closed,
  };
}
