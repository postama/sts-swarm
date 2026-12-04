import { access, copyFile, cp, mkdir, mkdtemp, rename, rm, writeFile } from "node:fs/promises";
import { join } from "node:path";
import { parseArgs } from "node:util";
import { controlAssets, cookedAssets, mix, ortAssets, ortDist, tacticalAssets } from "./hosting.mjs";

const { values } = parseArgs({ options: { "skip-build": { type: "boolean" } } });
const web = import.meta.dirname;
const dist = join(web, "../dist");

if (!values["skip-build"]) {
  mix("popcorn.cook", "--out-dir", "web/out");
  mix("spire_swarm.reference", "web/swarm-reference.json");
}

for (const asset of await cookedAssets()) await access(join(web, asset));

const staging = await mkdtemp(`${dist}.tmp-`);
try {
  for (const asset of new Set([
    "swarm.html", "swarm.mjs", "rtc_room.mjs", "protocol.mjs", "worker_pool.mjs",
    "durable_room.mjs", "swarm-reference.json", ...controlAssets, ...tacticalAssets,
  ])) {
    await copyFile(join(web, asset), join(staging, asset));
  }
  await mkdir(join(staging, "ort"));
  for (const asset of ortAssets) await copyFile(join(ortDist, asset), join(staging, "ort", asset));
  await cp(join(web, "out"), join(staging, "out"), { recursive: true });
  await writeFile(join(staging, "index.html"), `<!doctype html>
<html lang="en">
<head>
  <meta charset="utf-8">
  <script>location.replace("/control.html" + location.search + location.hash)</script>
  <noscript><meta http-equiv="refresh" content="0; url=/control.html"></noscript>
  <title>Spire Swarm Control</title>
</head>
<body><a href="/control.html">Open Spire Swarm Control</a></body>
</html>
`);
  await writeFile(join(staging, "_headers"), `/*
  Cross-Origin-Opener-Policy: same-origin
  Cross-Origin-Embedder-Policy: require-corp
`);
  await rm(dist, { recursive: true, force: true });
  await rename(staging, dist);
} finally {
  await rm(staging, { recursive: true, force: true });
}
console.log(`Built Cloudflare deployment assets in ${dist}`);
