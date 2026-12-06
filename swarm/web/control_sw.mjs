export function controlServiceWorker(shellAssets, engineVersion) {
  const shell = [
    "/index.html", "/control.html", "/swarm.html", "/manifest.webmanifest",
    "/control-192.png", "/control-512.png", "/swarm-reference.json",
    ...shellAssets.map((asset) => `/assets/${asset}`),
  ];
  const cacheName = `spire-control-ui-${engineVersion.slice(0, 12)}-${shellAssets.join("-")}`;
  return `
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
`;
}
