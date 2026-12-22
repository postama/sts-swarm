import assert from "node:assert/strict";
import { spawn } from "node:child_process";
import { once } from "node:events";
import { mkdtemp, readFile, rm } from "node:fs/promises";
import { createConnection } from "node:net";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { setTimeout as delay } from "node:timers/promises";
import { parseArgs } from "node:util";
import { inviteLifetimeMs, roomAdmission, signInvite } from "../signaling/invite.mjs";
import { attachRelay } from "../signaling/local.mjs";
import { roomName } from "../signaling/room.mjs";
import { waitFor, withChrome } from "./chrome.mjs";
import { loadSwarmAssets, serve } from "./hosting.mjs";
import { buildSignedFixture } from "./signed_fixture.mjs";

const { values: options } = parseArgs({
  options: {
    headless: { type: "boolean" },
    "skip-build": { type: "boolean" },
    chrome: { type: "string" },
  },
});
if (!options.headless) throw new Error("Run with --headless");

async function withPersistentProfileChrome(profileDir, chromePath, run, { timeoutMs = 120_000 } = {}) {
  const executable = chromePath ?? process.env.CHROME_BIN ??
    (process.platform === "darwin"
      ? "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome"
      : "chromium");
  await rm(join(profileDir, "DevToolsActivePort"), { force: true });
  const chrome = spawn(executable, [
    "--headless", `--user-data-dir=${profileDir}`, "--remote-debugging-port=0", "--no-first-run",
    "--disable-background-networking", "--disable-background-timer-throttling",
    "--disable-renderer-backgrounding", "--disable-backgrounding-occluded-windows",
    "--disable-component-update", "--disable-sync", "--log-level=3",
    "--allow-loopback-in-peer-connection", "--disable-features=WebRtcHideLocalIpsWithMdns",
    "about:blank",
  ], { stdio: ["ignore", "ignore", "inherit"] });
  const closed = once(chrome, "close");
  let socket;
  const timeout = AbortSignal.timeout(timeoutMs);
  const aborted = once(timeout, "abort").then(() => { throw new Error("Persistent Chrome timed out"); });

  try {
    return await Promise.race([
      closed.then(([code]) => { throw new Error(`Persistent Chrome exited early (code ${code})`); }),
      aborted,
      (async () => {
        const endpoint = await waitFor(async () => {
          try {
            const contents = await readFile(join(profileDir, "DevToolsActivePort"), "utf8");
            const [port, path] = contents.trim().split("\n");
            return path && `ws://127.0.0.1:${port}${path}`;
          } catch (error) {
            if (error.code !== "ENOENT") throw error;
          }
        }, "persistent Chrome DevTools", 15_000);
        socket = new WebSocket(endpoint);
        await once(socket, "open");
        let seq = 0;
        const pending = new Map();
        socket.addEventListener("message", ({ data }) => {
          const reply = JSON.parse(data);
          const p = pending.get(reply.id);
          if (!p) return;
          pending.delete(reply.id);
          if (reply.error) p.reject(new Error(reply.error.message));
          else p.resolve(reply.result);
        });
        const call = async (method, params = {}, sessionId) => {
          const id = ++seq;
          const d = Promise.withResolvers();
          pending.set(id, d);
          socket.send(JSON.stringify({ id, method, params, sessionId }));
          return await d.promise;
        };
        const evaluate = async (sessionId, expression) => {
          const { result, exceptionDetails } = await call("Runtime.evaluate", {
            expression, awaitPromise: true, returnByValue: true,
          }, sessionId);
          if (exceptionDetails) throw new Error(result.description ?? exceptionDetails.text);
          return result.value;
        };
        const open = async (url, beforeJoin) => {
          const { targetId } = await call("Target.createTarget", { url: "about:blank" });
          const { sessionId } = await call("Target.attachToTarget", { targetId, flatten: true });
          let targetUrl = url;
          if (beforeJoin) {
            const manual = new URL(url);
            manual.searchParams.set("manual", "1");
            targetUrl = manual.href;
          }
          await call("Page.navigate", { url: targetUrl }, sessionId);
          await waitFor(() => evaluate(sessionId, "Boolean(window.swarmStatus)"), "swarm page");
          if (beforeJoin) {
            await evaluate(sessionId, beforeJoin);
            await evaluate(sessionId, 'document.querySelector("#join").click()');
          }
          return { sessionId, targetId };
        };
        return await run({ call, evaluate, open });
      })(),
    ]);
  } finally {
    socket?.close();
    if (chrome.pid && chrome.exitCode === null) chrome.kill();
    await closed.catch(() => {});
  }
}

async function startPrivateServer(assets, pin) {
  return await serve(assets, {
    port: 0,
    attach: (server) => attachRelay(server, { adminKey: pin }),
    handleRequest: async (request, response) => {
      const url = new URL(request.url, "http://127.0.0.1");
      const room = roomName(url.pathname);
      if (!room) return false;
      const denied = await roomAdmission(url, room, pin, request.headers.upgrade);
      if (!denied) return false;
      response.writeHead(denied.status, Object.fromEntries(denied.headers.entries()));
      response.end(await denied.text());
      return true;
    },
  });
}

async function stopServer(service) {
  if (!service) return;
  for (const socket of service.relay.clients) socket.terminate();
  service.relay.close();
  service.server.closeAllConnections();
  await new Promise((resolve) => service.server.close(() => resolve()));
}

function isPortOpen(port) {
  return new Promise((resolve) => {
    const socket = createConnection({ host: "127.0.0.1", port });
    socket.once("connect", () => { socket.destroy(); resolve(true); });
    socket.once("error", () => { socket.destroy(); resolve(false); });
  });
}

const assets = await loadSwarmAssets(options["skip-build"]);
assets.set("/test-local-store.mjs", {
  raw: await readFile(new URL("./local_store.mjs", import.meta.url)),
  type: "text/javascript",
});
const { engine_version: engineVersion } = JSON.parse(assets.get("/engine-version.json").raw.toString("utf8"));

// --- Part 1: Designated zero-rollout admin + coexisting verification-only monitor + restart recovery ---
const room = "ownership-02a";
const fixture = await buildSignedFixture(room, engineVersion, { includeTrainResults: true });
const validInvite = await signInvite({ room, exp: Date.now() + inviteLifetimeMs }, fixture.keys.privateKey);
const service = await startPrivateServer(assets, fixture.pin);
const adminProfileDir = await mkdtemp(join(tmpdir(), "sp-own-admin-"));
const expectedEvalId = "paired-m5-fixture:5:eval";

try {
  await withChrome(options.chrome, async (devtools) => {
    // 1. Verification-only publisher holds the completed train5 + training5 (missing eval5).
    const { browserContextId: pubCtx } = await devtools.call("Target.createBrowserContext");
    const pubUrl = new URL("/control.html", service.origin);
    pubUrl.searchParams.set("room", room);
    pubUrl.searchParams.set("admin", fixture.pin);
    pubUrl.searchParams.set("invite", validInvite);
    const pubTab = await devtools.open(pubUrl.href, `(async () => {
      const { LocalStore } = await import("/test-local-store.mjs");
      const store = new LocalStore(${JSON.stringify({ room, publicHex: fixture.pin, engineVersion })});
      await store.persist(${JSON.stringify(fixture.messages)});
    })()`, { browserContextId: pubCtx });
    await waitFor(
      () => devtools.evaluate(pubTab.sessionId, "swarmStatus().joined && swarmStatus().experiments.length === 3"),
      "verification-only publisher joins with seeded train5+training5",
    );

    // 2. Coexisting verification-only monitor (no admin key in localStorage, workers: 0).
    const { browserContextId: monCtx } = await devtools.call("Target.createBrowserContext");
    const monTab = await devtools.open(pubUrl.href, undefined, { browserContextId: monCtx });
    await waitFor(
      () => devtools.evaluate(monTab.sessionId, "swarmStatus().joined && swarmStatus().experiments.length === 3"),
      "verification-only monitor syncs 3 manifests",
    );
    const monInitial = await devtools.evaluate(monTab.sessionId, "swarmStatus()");
    assert.equal(monInitial.canSign, false, "monitor must not have signing authority");
    assert.equal(monInitial.workers, 0, "monitor must have zero rollout workers");

    // Wait across multiple OTP tick intervals: verification-only peers must NOT advance train5 -> eval5.
    await delay(2_500);
    const monStillWaiting = await devtools.evaluate(monTab.sessionId, "swarmStatus()");
    assert.equal(monStillWaiting.experiments.length, 3);
    assert.equal(monStillWaiting.experiments.some((e) => e.manifest.id === expectedEvalId), false);

    // 3. Start designated zero-rollout admin on its persistent profile; it must advance train5 -> eval5.
    const wsOrigin = service.origin.replace(/^http/, "ws");
    const keyStorageKey = `spire-admin:${wsOrigin}/${room}`;
    let firstEvalManifest;
    await withPersistentProfileChrome(adminProfileDir, options.chrome, async (adminDev) => {
      const adminTab = await adminDev.open(pubUrl.href, `(() => {
        localStorage.setItem(${JSON.stringify(keyStorageKey)}, ${JSON.stringify(JSON.stringify(fixture.backup))});
      })()`);
      const adminStatus = await waitFor(async () => {
        const s = await adminDev.evaluate(adminTab.sessionId, "swarmStatus()");
        const evalEntry = s.experiments.find((e) => e.manifest.id === expectedEvalId);
        return s.joined && s.canSign && evalEntry ? { s, evalEntry } : null;
      }, "designated zero-rollout admin advances missing eval5", 30_000);
      assert.equal(adminStatus.s.canSign, true);
      assert.equal(adminStatus.s.workers, 0, "designated admin advances with zero rollout workers");
      firstEvalManifest = adminStatus.evalEntry.manifest;
      assert.equal(firstEvalManifest.phase, "eval");
      assert.equal(firstEvalManifest.model_revision, fixture.training5.model_revision);
      assert.equal(firstEvalManifest.eval_runs, 7);
    });

    // Verify coexisting monitor observed the exact signed eval5 manifest without signing.
    const monAfterAdvance = await waitFor(async () => {
      const s = await devtools.evaluate(monTab.sessionId, "swarmStatus()");
      const evalEntry = s.experiments.find((e) => e.manifest.id === expectedEvalId);
      return evalEntry ? { s, evalEntry } : null;
    }, "monitor receives eval5 from designated admin", 20_000);
    assert.equal(monAfterAdvance.s.canSign, false);
    assert.equal(monAfterAdvance.s.workers, 0);
    assert.equal(monAfterAdvance.evalEntry.manifest.signature, firstEvalManifest.signature);
    assert.equal(monAfterAdvance.evalEntry.manifest.created_at, firstEvalManifest.created_at);

    // 4. Restart designated controller on the SAME persistent profile; verify no duplicate signed transition.
    await withPersistentProfileChrome(adminProfileDir, options.chrome, async (adminDev) => {
      const adminTab = await adminDev.open(pubUrl.href);
      await waitFor(
        () => adminDev.evaluate(adminTab.sessionId, `swarmStatus().joined && swarmStatus().canSign && swarmStatus().experiments.length === 4`),
        "restarted designated admin restores replica and reconnects",
        30_000,
      );
      await delay(2_500);
      const afterRestart = await adminDev.evaluate(adminTab.sessionId, "swarmStatus()");
      assert.equal(afterRestart.experiments.length, 4);
      const restoredEval = afterRestart.experiments.find((e) => e.manifest.id === expectedEvalId)?.manifest;
      assert.equal(restoredEval.signature, firstEvalManifest.signature);
      assert.equal(restoredEval.created_at, firstEvalManifest.created_at);
    });

    // Monitor still sees the exact same 4 manifests and unchanged eval5 signature.
    const monFinal = await devtools.evaluate(monTab.sessionId, "swarmStatus()");
    assert.equal(monFinal.experiments.length, 4);
    assert.equal(
      monFinal.experiments.find((e) => e.manifest.id === expectedEvalId)?.manifest.signature,
      firstEvalManifest.signature,
    );

    await devtools.close(monTab).catch(() => {});
    await devtools.close(pubTab).catch(() => {});
    await devtools.call("Target.disposeBrowserContext", { browserContextId: monCtx }).catch(() => {});
    await devtools.call("Target.disposeBrowserContext", { browserContextId: pubCtx }).catch(() => {});
  });
} finally {
  await stopServer(service);
  await rm(adminProfileDir, { recursive: true, force: true });
}

// --- Part 2: Demonstrate why an unrestricted second admin holding the same key is unsafe ---
const conflictRoom = "ownership-conflict-02a";
const conflictFixture = await buildSignedFixture(conflictRoom, engineVersion, { includeTrainResults: true });
const conflictInvite = await signInvite({ room: conflictRoom, exp: Date.now() + inviteLifetimeMs }, conflictFixture.keys.privateKey);
const conflictService = await startPrivateServer(assets, conflictFixture.pin);

try {
  await withChrome(options.chrome, async (devtools) => {
    const wsOrigin = conflictService.origin.replace(/^http/, "ws");
    const keyStorageKey = `spire-admin:${wsOrigin}/${conflictRoom}`;
    const url = new URL("/control.html", conflictService.origin);
    url.searchParams.set("room", conflictRoom);
    url.searchParams.set("admin", conflictFixture.pin);
    url.searchParams.set("invite", conflictInvite);

    // Two independent browser contexts (simulating two profiles or two devices) both hold the same admin key
    // and the completed train5+training5 replica. Because local locks do not coordinate separate profiles/devices,
    // both independently sign eval5 with different timestamps/signatures.
    const seedScript = `(async () => {
      localStorage.setItem(${JSON.stringify(keyStorageKey)}, ${JSON.stringify(JSON.stringify(conflictFixture.backup))});
      const { LocalStore } = await import("/test-local-store.mjs");
      const store = new LocalStore(${JSON.stringify({ room: conflictRoom, publicHex: conflictFixture.pin, engineVersion })});
      await store.persist(${JSON.stringify(conflictFixture.messages)});
    })()`;

    const { browserContextId: ctxA } = await devtools.call("Target.createBrowserContext");
    const { browserContextId: ctxB } = await devtools.call("Target.createBrowserContext");

    // Open admin A first (disconnected from B yet because B isn't open) so A signs eval5 locally.
    const tabA = await devtools.open(url.href, seedScript, { browserContextId: ctxA });
    const evalA = await waitFor(async () => {
      const s = await devtools.evaluate(tabA.sessionId, "swarmStatus()");
      return s.experiments.find((e) => e.manifest.id === expectedEvalId)?.manifest ?? null;
    }, "unrestricted admin A signs eval5", 30_000);
    await devtools.close(tabA).catch(() => {});

    // Open admin B (independent profile/device with the same key, e.g. partitioned or concurrent); B also signs eval5!
    const tabB = await devtools.open(url.href, seedScript, { browserContextId: ctxB });
    const evalB = await waitFor(async () => {
      const s = await devtools.evaluate(tabB.sessionId, "swarmStatus()");
      return s.experiments.find((e) => e.manifest.id === expectedEvalId)?.manifest ?? null;
    }, "unrestricted admin B independently signs eval5", 30_000);
    await devtools.close(tabB).catch(() => {});

    assert.equal(evalA.id, expectedEvalId);
    assert.equal(evalB.id, expectedEvalId);
    assert.notEqual(
      evalA.signature,
      evalB.signature,
      "two unrestricted admins holding the same key produce conflicting signatures for the same manifest id",
    );

    await devtools.call("Target.disposeBrowserContext", { browserContextId: ctxA }).catch(() => {});
    await devtools.call("Target.disposeBrowserContext", { browserContextId: ctxB }).catch(() => {});
  });
} finally {
  await stopServer(conflictService);
}

// --- Part 3: Verify report_fixture_server.mjs releases relay and browser cleanly on single SIGTERM ---
const fixtureServerPath = join(import.meta.dirname, "report_fixture_server.mjs");
const fixtureWorkDir = await mkdtemp(join(tmpdir(), "sp-fix-term-"));
try {
  let child;
  try {
    child = spawn(
      process.execPath,
      [fixtureServerPath, "--skip-build", "--port", "0", "--dir", fixtureWorkDir, ...(options.chrome ? ["--chrome", options.chrome] : [])],
      { env: process.env, stdio: ["ignore", "pipe", "pipe"] },
    );
    let stdout = "";
    let stderr = "";
    child.stdout.on("data", (d) => { stdout += d.toString("utf8"); });
    child.stderr.on("data", (d) => { stderr += d.toString("utf8"); });

    const ready = await waitFor(() => {
      const idx = stdout.indexOf('{\n  "ready": true');
      if (idx === -1) return null;
      try {
        const parsed = JSON.parse(stdout.slice(idx).trim());
        return parsed?.ready ? parsed : null;
      } catch {
        return null;
      }
    }, "report_fixture_server prints ready JSON", 45_000);

    const port = Number(new URL(ready.origin).port);
    assert.equal(await isPortOpen(port), true, "fixture relay should be listening before SIGTERM");

    const exited = once(child, "close");
    child.kill("SIGTERM");
    const [code, signal] = await Promise.race([
      exited,
      delay(10_000).then(() => {
        child.kill("SIGKILL");
        throw new Error(`report_fixture_server did not exit within 10s after SIGTERM (stderr: ${stderr})`);
      }),
    ]);
    assert.equal(code, 0, `expected clean exit 0 on SIGTERM, got code=${code} signal=${signal} stderr=${stderr}`);
    assert.equal(await isPortOpen(port), false, "fixture relay port must be released after SIGTERM");
  } finally {
    if (child && child.exitCode === null) child.kill("SIGKILL");
  }
} finally {
  await rm(fixtureWorkDir, { recursive: true, force: true });
}

console.log(JSON.stringify({ ok: true, suite: "ownership_fixture_test" }));
