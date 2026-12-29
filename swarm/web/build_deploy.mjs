import { spawnSync } from "node:child_process";
import { access, copyFile, cp, mkdir, mkdtemp, readdir, readFile, rename, rm, writeFile } from "node:fs/promises";
import { dirname, join, resolve } from "node:path";
import { parseArgs } from "node:util";
import { controlServiceWorker } from "./control_sw.mjs";
import { cookedAssets, mix, shippedRuntimeAssets } from "./hosting.mjs";
import { verifyDist } from "./verify_assets.mjs";

const { values } = parseArgs({ options: { "skip-build": { type: "boolean" }, "out-dir": { type: "string" } } });
const web = import.meta.dirname;
const dist = values["out-dir"] ? resolve(values["out-dir"]) : join(web, "../dist");

if (!values["skip-build"]) {
  const wasmPack = spawnSync("wasm-pack", [
    "build", "--target", "web", "--release",
    "--out-dir", "../../../swarm/web/rust_wasm",
    join(web, "../../sim/crates/spire_wasm"),
    "--", "--offline",
  ], {
    cwd: join(web, "../.."),
    env: { ...process.env, PATH: `/opt/homebrew/opt/rustup/bin:${process.env.PATH ?? ""}` },
    stdio: "inherit",
  });
  if (wasmPack.error) throw wasmPack.error;
  if (wasmPack.status !== 0) throw new Error("wasm-pack build for spire_wasm failed");
  mix("popcorn.cook", "--out-dir", "web/out");
  mix("spire_swarm.engine_version", "web/engine-version.json");
}

for (const asset of await cookedAssets()) await access(join(web, asset));

const staging = await mkdtemp(`${dist}.tmp-`);
try {
  const ui = spawnSync("npm", ["run", "build", "--", "--outDir", staging], {
    cwd: join(web, "../ui"), stdio: "inherit",
  });
  if (ui.error) throw ui.error;
  if (ui.status !== 0) throw new Error("Vite build failed. Install UI dependencies with npm ci --prefix ui.");

  const { engine_version: engineVersion } = JSON.parse(await readFile(join(web, "engine-version.json"), "utf8"));
  for (const directory of [staging, join(staging, "engine", engineVersion)]) {
    for (const asset of shippedRuntimeAssets) {
      const dest = join(directory, asset);
      await mkdir(dirname(dest), { recursive: true });
      await copyFile(join(web, asset), dest);
    }
  }
  await cp(join(web, "out"), join(staging, "out"), { recursive: true });
  await cp(join(web, "out"), join(staging, "engine", engineVersion, "out"), { recursive: true });
  await writeFile(join(staging, "_headers"), `/*
  Cross-Origin-Opener-Policy: same-origin
  Cross-Origin-Embedder-Policy: require-corp

/engine/*
  Cache-Control: public, max-age=31536000, immutable

/engine/:version/out/*
  ! Cache-Control
  Cache-Control: public, max-age=0, must-revalidate

/engine/:version/out/otp/lib/*
  ! Cache-Control
  Cache-Control: public, max-age=31536000, immutable
`);

  const builtShellAssets = (await readdir(join(staging, "assets")))
    .filter((asset) => asset.startsWith("index-") || asset.startsWith("observer-") || asset.startsWith("controller-") || asset.startsWith("session-") || asset.startsWith("behavior_patterns-"))
    .sort();
  const observerBootAssets = [
    `/engine/${engineVersion}/control_vm.mjs`,
    ...(await cookedAssets()).map((asset) => `/engine/${engineVersion}/${asset}`),
  ];
  await writeFile(join(staging, "control-sw.js"),
    controlServiceWorker(builtShellAssets, engineVersion, observerBootAssets, shippedRuntimeAssets));
  await verifyDist(staging);
  await rm(dist, { recursive: true, force: true });
  await rename(staging, dist);
} finally {
  await rm(staging, { recursive: true, force: true });
}
console.log(`Built Cloudflare deployment assets in ${dist}`);
