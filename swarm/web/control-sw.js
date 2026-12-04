const cacheName = "spire-control-v7";
const shell = [
  "./control.html", "./control.mjs", "./manifest.webmanifest", "./control-192.png", "./control-512.png",
  "./swarm-reference.json", "./protocol.mjs", "./mesh_room.mjs", "./rtc_room.mjs", "./durable_room.mjs", "./blobs.mjs",
];
const paths = new Map(shell.map((path) => [new URL(path, self.location).pathname, path]));

self.addEventListener("install", (event) => {
  event.waitUntil(caches.open(cacheName).then((cache) => cache.addAll(shell)));
});

self.addEventListener("activate", (event) => {
  event.waitUntil(Promise.all([
    self.clients.claim(),
    caches.keys().then((keys) => Promise.all(keys.filter((key) =>
      key.startsWith("spire-control-") && key !== cacheName).map((key) => caches.delete(key)))),
  ]));
});

self.addEventListener("fetch", (event) => {
  const url = new URL(event.request.url);
  const path = paths.get(url.pathname);
  if (event.request.method !== "GET" || url.origin !== self.location.origin || !path) return;
  event.respondWith(fetch(event.request).catch(() =>
    caches.open(cacheName).then((cache) => cache.match(path))));
});
