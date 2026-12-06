import { spawnSync } from "node:child_process";
import { access, copyFile, cp, mkdtemp, readdir, readFile, rename, rm, writeFile } from "node:fs/promises";
import { join, resolve } from "node:path";
import { parseArgs } from "node:util";
import { controlServiceWorker } from "./control_sw.mjs";
import { cookedAssets, mix, tacticalAssets } from "./hosting.mjs";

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
  await cp(join(web, "out"), join(staging, "out"), { recursive: true });
  await writeFile(join(staging, "_headers"), `/*
  Cross-Origin-Opener-Policy: same-origin
  Cross-Origin-Embedder-Policy: require-corp
`);

  const shellAssets = (await readdir(join(staging, "assets"))).filter((asset) => asset.startsWith("index-"));
  const { manifest } = JSON.parse(await readFile(join(staging, "swarm-reference.json"), "utf8"));
  const engineVersion = manifest.engine_version;
  await writeFile(join(staging, "control-sw.js"), controlServiceWorker(shellAssets, engineVersion));
  await rm(dist, { recursive: true, force: true });
  await rename(staging, dist);
} finally {
  await rm(staging, { recursive: true, force: true });
}
console.log(`Built Cloudflare deployment assets in ${dist}`);
