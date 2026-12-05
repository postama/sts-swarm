import { spawnSync } from "node:child_process";
import { access, copyFile, cp, mkdir, mkdtemp, readdir, rename, rm, writeFile } from "node:fs/promises";
import { join, resolve } from "node:path";
import { parseArgs } from "node:util";
import { cookedAssets, mix, ortAssets, ortDist, tacticalAssets } from "./hosting.mjs";

const { values } = parseArgs({ options: { "skip-build": { type: "boolean" }, "out-dir": { type: "string" } } });
const web = import.meta.dirname;
const dist = values["out-dir"] ? resolve(values["out-dir"]) : join(web, "../dist");

if (!values["skip-build"]) {
  mix("popcorn.cook", "--out-dir", "web/out");
  mix("spire_swarm.reference", "web/swarm-reference.json");
}

for (const asset of await cookedAssets()) await access(join(web, asset));

const staging = await mkdtemp(`${dist}.tmp-`);
try {
  const ui = spawnSync("npm", ["run", "build", "--", "--outDir", staging], {
    cwd: join(web, "../ui"), stdio: "inherit",
  });
  if (ui.error) throw ui.error;
  if (ui.status !== 0) throw new Error("Vite build failed. Install UI dependencies with npm ci --prefix ui.");

  for (const asset of ["worker_pool.mjs", "replay.mjs", "protocol.mjs", "swarm-reference.json", ...tacticalAssets]) {
    await copyFile(join(web, asset), join(staging, asset));
  }
  await mkdir(join(staging, "ort"));
  for (const asset of ortAssets) await copyFile(join(ortDist, asset), join(staging, "ort", asset));
  await cp(join(web, "out"), join(staging, "out"), { recursive: true });
  await writeFile(join(staging, "_headers"), `/*
  Cross-Origin-Opener-Policy: same-origin
  Cross-Origin-Embedder-Policy: require-corp
`);

  const shellAssets = (await readdir(join(staging, "assets"))).filter((asset) => asset.startsWith("index-"));
  const shell = [
    "/index.html", "/control.html", "/swarm.html", "/manifest.webmanifest",
    "/control-192.png", "/control-512.png", "/swarm-reference.json",
    ...shellAssets.map((asset) => `/assets/${asset}`),
  ];
  const cacheName = `spire-control-ui-${shellAssets.join("-")}`;
  await writeFile(join(staging, "control-sw.js"), `
const cacheName = ${JSON.stringify(cacheName)};
const shell = ${JSON.stringify(shell)};
self.addEventListener("install", (event) => {
  event.waitUntil(caches.open(cacheName).then((cache) => cache.addAll(shell)).then(() => self.skipWaiting()));
});
self.addEventListener("activate", (event) => {
  event.waitUntil(Promise.all([
    self.clients.claim(),
    caches.keys().then((keys) => Promise.all(keys.filter((key) =>
      key.startsWith("spire-control-") && key !== cacheName).map((key) => caches.delete(key)))),
  ]));
});
self.addEventListener("fetch", (event) => {
  const { origin, pathname } = new URL(event.request.url);
  const path = pathname === "/" ? "/index.html" : pathname;
  if (event.request.method !== "GET" || origin !== self.location.origin || !shell.includes(path)) return;
  event.respondWith(fetch(event.request).catch(() => caches.open(cacheName).then((cache) => cache.match(path))));
});
`);
  await rm(dist, { recursive: true, force: true });
  await rename(staging, dist);
} finally {
  await rm(staging, { recursive: true, force: true });
}
console.log(`Built Cloudflare deployment assets in ${dist}`);
