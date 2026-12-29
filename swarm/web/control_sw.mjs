import { createHash } from "node:crypto";
import { staticShellAssets } from "./hosting.mjs";

export function controlServiceWorker(shellAssets, engineVersion, observerBootAssets = [], runtimeAssets = []) {
  const shell = [...new Set([
    "/index.html", "/control.html", "/swarm.html", "/observer.html", "/controller.html",
    ...staticShellAssets.map((path) => `/${path}`), "/engine-version.json",
    ...shellAssets.map((asset) => `/assets/${asset}`),
    ...observerBootAssets.map((asset) => (asset.startsWith("/") ? asset : `/${asset}`)),
  ])];
  const pinned = runtimeAssets.map((asset) => `/engine/${engineVersion}/${asset}`);
  const digest = createHash("sha256").update([...shell, ...pinned].join("\n")).digest("hex").slice(0, 12);
  const cacheName = `spire-control-ui-${engineVersion.slice(0, 12)}-${digest}`;
  return `
const cacheName = ${JSON.stringify(cacheName)};
const shell = ${JSON.stringify(shell)};
const pinned = ${JSON.stringify(pinned)};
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
  if (event.request.method !== "GET" || origin !== self.location.origin) return;
  const runtime = pinned.includes(path);
  if (!runtime && !shell.includes(path)) return;
  event.respondWith(fetch(event.request).then(async (response) => {
    if (runtime && response.ok) {
      await caches.open(cacheName).then((cache) => cache.put(path, response.clone())).catch(() => {});
    }
    return response;
  }, () => caches.open(cacheName).then((cache) => cache.match(path))));
});
`;
}
