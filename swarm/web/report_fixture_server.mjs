import { chmod, mkdir, mkdtemp, readFile, rm, writeFile } from "node:fs/promises";
import { join } from "node:path";
import { setTimeout as delay } from "node:timers/promises";
import { parseArgs } from "node:util";
import { inviteLifetimeMs, roomAdmission, signInvite } from "../signaling/invite.mjs";
import { attachRelay } from "../signaling/local.mjs";
import { roomName } from "../signaling/room.mjs";
import { waitFor, withChrome } from "./chrome.mjs";
import { loadSwarmAssets, serve } from "./hosting.mjs";
import { buildThreeSeriesFixture } from "./signed_fixture.mjs";

const { values: options } = parseArgs({
  options: {
    "skip-build": { type: "boolean", default: true },
    port: { type: "string", default: "0" },
    dir: { type: "string" },
    chrome: { type: "string" },
    room: { type: "string", default: "review-fixture" },
  },
});

const assets = await loadSwarmAssets(options["skip-build"]);
assets.set("/test-local-store.mjs", {
  raw: await readFile(new URL("./local_store.mjs", import.meta.url)),
  type: "text/javascript",
});
const { engine_version: engineVersion } = JSON.parse(assets.get("/engine-version.json").raw.toString("utf8"));
const fixture = await buildThreeSeriesFixture(options.room, engineVersion);
const validInvite = await signInvite({ room: options.room, exp: Date.now() + inviteLifetimeMs }, fixture.keys.privateKey);

const workDir = options.dir ? options.dir : await mkdtemp(join("/tmp", "sp-fix-"));
await mkdir(workDir, { recursive: true, mode: 0o700 });
const stateDir = join(workDir, "state");
const inviteFile = join(workDir, "invite.tok");
const configFile = join(workDir, "observer.json");

const service = await serve(assets, {
  port: Number(options.port) || 0,
  attach: (server) => attachRelay(server, { adminKey: fixture.pin }),
  handleRequest: async (request, response) => {
    const url = new URL(request.url, "http://127.0.0.1");
    const room = roomName(url.pathname);
    if (!room) return false;
    const denied = await roomAdmission(url, room, fixture.pin, request.headers.upgrade);
    if (!denied) return false;
    response.writeHead(denied.status, Object.fromEntries(denied.headers.entries()));
    response.end(await denied.text());
    return true;
  },
});

await writeFile(inviteFile, `${validInvite}\n`, { mode: 0o600 });
await chmod(inviteFile, 0o600);
await writeFile(
  configFile,
  JSON.stringify(
    {
      origin: service.origin,
      room: options.room,
      admin: fixture.pin,
      engineVersion,
      inviteFile,
      ...(options.chrome ? { chrome: options.chrome } : {}),
    },
    null,
    2,
  ),
  { mode: 0o600 },
);

const manifestCount = new Set(fixture.messages.filter((m) => m.type === "manifest").map((m) => m.id)).size;

let serviceClosed = false;
function closeService() {
  if (serviceClosed) return;
  serviceClosed = true;
  for (const socket of service.relay.clients) socket.terminate();
  service.relay.close();
  service.server.closeAllConnections();
  service.server.close();
}

const stopSignal = Promise.withResolvers();
const onSignal = () => {
  closeService();
  stopSignal.resolve();
};
process.on("SIGINT", onSignal);
process.on("SIGTERM", onSignal);

try {
  await withChrome(options.chrome, async (devtools) => {
    const { browserContextId } = await devtools.call("Target.createBrowserContext");
    const pubUrl = new URL("/control.html", service.origin);
    pubUrl.searchParams.set("room", options.room);
    pubUrl.searchParams.set("admin", fixture.pin);
    pubUrl.searchParams.set("invite", validInvite);
    const tab = await devtools.open(
      pubUrl.href,
      `(async () => {
        const { LocalStore } = await import("/test-local-store.mjs");
        const store = new LocalStore(${JSON.stringify({ room: options.room, publicHex: fixture.pin, engineVersion })});
        await store.persist(${JSON.stringify(fixture.messages)});
      })()`,
      { browserContextId },
    );
    await waitFor(
      () => devtools.evaluate(tab.sessionId, `swarmStatus().joined && swarmStatus().experiments.length === ${manifestCount}`),
      "fixture publisher joins relay",
    );

    console.log(JSON.stringify({
      ready: true,
      origin: service.origin,
      room: options.room,
      admin: fixture.pin,
      engineVersion,
      configFile,
      stateDir,
      series: fixture.series,
      commands: {
        start: `./swarm/bin/spire swarm start --config ${configFile} --state-dir ${stateDir} --json`,
        status: `./swarm/bin/spire swarm status --state-dir ${stateDir} --json`,
        list: `./swarm/bin/spire experiments list --limit 3 --state-dir ${stateDir} --json`,
        show: `./swarm/bin/spire experiments show ${fixture.series.alpha} --state-dir ${stateDir} --json`,
        compare: `./swarm/bin/spire rounds compare ${fixture.series.alpha} 2 3 --state-dir ${stateDir} --json`,
        stop: `./swarm/bin/spire swarm stop --state-dir ${stateDir} --json`,
      },
    }, null, 2));

    await stopSignal.promise;
    await Promise.race([
      (async () => {
        await devtools.close(tab).catch(() => {});
        await devtools.call("Target.disposeBrowserContext", { browserContextId }).catch(() => {});
      })(),
      delay(1_500),
    ]);
  });
} finally {
  closeService();
  if (!options.dir) {
    await rm(workDir, { recursive: true, force: true });
  }
}
