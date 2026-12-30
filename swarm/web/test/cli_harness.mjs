import { spawn } from "node:child_process";
import { chmod, writeFile } from "node:fs/promises";
import { createConnection } from "node:net";
import { join } from "node:path";
import { parseArgs } from "node:util";
import { roomAdmission } from "../../signaling/invite.mjs";
import { attachRelay } from "../../signaling/local.mjs";
import { roomName } from "../../signaling/room.mjs";
import { waitFor } from "../chrome.mjs";
import { serve } from "../hosting.mjs";

export const SPIRE_BIN = join(import.meta.dirname, "../../bin/spire");

export function headlessOptions() {
  const { values: options } = parseArgs({
    options: {
      headless: { type: "boolean" },
      "skip-build": { type: "boolean" },
      chrome: { type: "string" },
    },
  });
  if (!options.headless) throw new Error("Run with --headless");
  return options;
}

export function runSpire(args, { env = {} } = {}) {
  return new Promise((resolve, reject) => {
    const child = spawn(process.execPath, [SPIRE_BIN, ...args], {
      env: { ...process.env, ...env },
      stdio: ["ignore", "pipe", "pipe"],
    });
    let stdout = "";
    let stderr = "";
    child.stdout.on("data", (d) => { stdout += d.toString("utf8"); });
    child.stderr.on("data", (d) => { stderr += d.toString("utf8"); });
    child.once("error", reject);
    child.once("close", (code) => {
      let json = null;
      try { json = JSON.parse(stdout.trim()); } catch {}
      resolve({ code, stdout, stderr, json, bytes: Buffer.byteLength(stdout) });
    });
  });
}

export function sendRawSocket(socketPath, payload) {
  return new Promise((resolve, reject) => {
    const client = createConnection({ path: socketPath });
    let out = "";
    client.on("error", reject);
    client.on("connect", () => client.write(payload));
    client.on("data", (d) => { out += d.toString("utf8"); });
    client.on("end", () => {
      try {
        resolve(JSON.parse(out.trim()));
      } catch (err) {
        reject(new Error(`Invalid JSON from socket: ${out} (${err.message})`));
      }
    });
  });
}

export async function startFixtureServer(assets, pin, port = 0, onRequest = null) {
  return await serve(assets, {
    port,
    attach: (server) => attachRelay(server, { adminKey: pin }),
    handleRequest: async (request, response) => {
      const url = new URL(request.url, "http://127.0.0.1");
      onRequest?.(url.pathname);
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

export async function stopFixtureServer(service) {
  if (!service) return;
  for (const socket of service.relay.clients) socket.terminate();
  service.relay.close();
  service.server.closeAllConnections();
  await new Promise((resolve) => service.server.close(() => resolve()));
}

export async function openPublisher(devtools, origin, room, pin, engineVersion, validInvite, messages) {
  const { browserContextId } = await devtools.call("Target.createBrowserContext");
  const pubUrl = new URL("/control.html", origin);
  pubUrl.searchParams.set("room", room);
  pubUrl.searchParams.set("admin", pin);
  pubUrl.searchParams.set("invite", validInvite);
  const manifestCount = new Set(messages.filter((m) => m.type === "manifest").map((m) => m.id)).size;
  const tab = await devtools.open(pubUrl.href, `(async () => {
    const { LocalStore } = await import("/test-local-store.mjs");
    const store = new LocalStore(${JSON.stringify({ room, publicHex: pin, engineVersion })});
    await store.persist(${JSON.stringify(messages)});
  })()`, { browserContextId });
  await waitFor(
    () => devtools.evaluate(tab.sessionId, `swarmStatus().joined && swarmStatus().experiments.length === ${manifestCount}`),
    "control-only publisher joins private relay",
  );
  return {
    tab,
    browserContextId,
    close: async () => {
      await devtools.close(tab).catch(() => {});
      await devtools.call("Target.disposeBrowserContext", { browserContextId }).catch(() => {});
    },
  };
}

export async function writeJson(path, obj, mode = 0o600) {
  await writeFile(path, `${JSON.stringify(obj, null, 2)}\n`, { mode });
  await chmod(path, mode);
}
