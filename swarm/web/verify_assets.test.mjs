import assert from "node:assert/strict";
import { createHash } from "node:crypto";
import { spawnSync } from "node:child_process";
import { cp, mkdtemp, readFile, readdir, rm, writeFile, mkdir } from "node:fs/promises";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { test } from "node:test";
import { shippedRuntimeAssets, staticShellAssets } from "./hosting.mjs";
import { verifyDist } from "./verify_assets.mjs";

const viteConfig = (await import("../ui/vite.config.js")).default;

const web = import.meta.dirname;
const swarm = join(web, "..");

async function builtDist() {
  const root = await mkdtemp(join(tmpdir(), "spire-verify-test-"));
  const dist = join(root, "dist");
  const result = spawnSync(process.execPath, [join(web, "build_deploy.mjs"), "--skip-build", "--out-dir", dist], {
    cwd: swarm, encoding: "utf8",
  });
  assert.equal(result.status, 0, result.stderr || result.stdout);
  return { root, dist };
}

test("verifies production dist, Vite config, and generated WASM exports", async (t) => {
  const { root, dist } = await builtDist();
  t.after(() => rm(root, { recursive: true, force: true }));
  await verifyDist(dist);
  await verifyViteConfig(viteConfig);

  await t.test("rejects a missing shipped dependency", async () => {
    const copy = join(root, "missing");
    await cp(dist, copy, { recursive: true });
    await rm(join(copy, "control_vm.mjs"));
    await assert.rejects(verifyDist(copy), /Missing shipped asset: \/control_vm\.mjs/);
  });

  await t.test("rejects cooked asset headers without manifest revalidation", async () => {
    const copy = join(root, "missing-cooked-revalidation");
    await cp(dist, copy, { recursive: true });
    const path = join(copy, "_headers");
    const headers = await readFile(path, "utf8");
    await writeFile(path, headers.replace(/\n\/engine\/:version\/out\/\*[\s\S]*?(?=\n\/engine\/:version\/out\/otp\/lib\/\*)/, ""));
    await assert.rejects(verifyDist(copy), /Missing cooked asset revalidation headers/);
  });

  await t.test("rejects cooked asset revalidation moved to a narrower rule", async () => {
    const copy = join(root, "narrow-cooked-revalidation");
    await cp(dist, copy, { recursive: true });
    const path = join(copy, "_headers");
    const headers = await readFile(path, "utf8");
    const directives = "  ! Cache-Control\n  Cache-Control: public, max-age=0, must-revalidate";
    assert(headers.includes(directives), "expected cooked asset revalidation directives");
    await writeFile(path, headers.replace(directives, "") + "\n/engine/:version/out/otp/manifest.json\n" + directives + "\n");
    await assert.rejects(verifyDist(copy), /Missing cooked asset revalidation headers/);
  });

  await t.test("rejects missing or different pinned cooked Popcorn assets", async () => {
    const version = JSON.parse(await readFile(join(dist, "engine-version.json"), "utf8")).engine_version;
    const missing = join(root, "missing-pinned-cooked");
    await cp(dist, missing, { recursive: true });
    await rm(join(missing, "engine", version, "out/worker.mjs"));
    await assert.rejects(verifyDist(missing), /Missing pinned cooked Popcorn asset: \/engine\/[a-f0-9]+\/out\/worker\.mjs/);
    const different = join(root, "different-pinned-cooked");
    await cp(dist, different, { recursive: true });
    await writeFile(join(different, "engine", version, "out/worker.mjs"), "different");
    await assert.rejects(verifyDist(different), /Root and pinned cooked Popcorn asset differ: out\/worker\.mjs/);
  });

  await t.test("rejects an unreferenced runtime asset", async () => {
    const copy = join(root, "unreferenced");
    await cp(dist, copy, { recursive: true });
    const version = JSON.parse(await readFile(join(copy, "engine-version.json"), "utf8")).engine_version;
    for (const directory of [copy, join(copy, "engine", version)]) {
      await mkdir(directory, { recursive: true });
      await writeFile(join(directory, "dead-runtime.mjs"), "export {};");
    }
    await updatePinned(copy, version, (pinned) => [...pinned, `/engine/${version}/dead-runtime.mjs`]);
    await assert.rejects(verifyDist(copy, { runtimeAssets: [...shippedRuntimeAssets, "dead-runtime.mjs"] }), /Unreferenced runtime asset: dead-runtime\.mjs/);
  });

  await t.test("rejects a missing transitive worker dependency", async () => {
    const copy = join(root, "missing-transitive");
    await cp(dist, copy, { recursive: true });
    const version = JSON.parse(await readFile(join(copy, "engine-version.json"), "utf8")).engine_version;
    await rm(join(copy, "tactical_gpu.wgsl"));
    await rm(join(copy, "engine", version, "tactical_gpu.wgsl"));
    await updatePinned(copy, version, (pinned) => pinned.filter((path) => !path.endsWith("/tactical_gpu.wgsl")));
    const runtimeAssets = shippedRuntimeAssets.filter((path) => path !== "tactical_gpu.wgsl");
    await assert.rejects(verifyDist(copy, { runtimeAssets }), /Missing shipped asset: \/tactical_gpu\.wgsl/);
  });

  await t.test("rejects a concrete wrong engine version URL", async () => {
    const copy = join(root, "wrong-engine-version");
    await cp(dist, copy, { recursive: true });
    const session = (await readdir(join(copy, "assets"))).find((path) => /^session-.*\.js$/.test(path));
    assert(session, "expected the assigned session bundle");
    const sessionPath = join(copy, "assets", session);
    const source = await readFile(sessionPath, "utf8");
    for (const suffix of ["", "?v=1", "#worker", '?v=${encodeURIComponent("build 1")}']) {
      const changed = source.replace(/`\/engine\/\$\{[^}]+\}\/train_worker\.mjs`/, `\`/engine/wrong-version/train_worker.mjs${suffix}\``);
      assert.notEqual(changed, source, "expected an assigned pinned worker URL in the session bundle");
      await writeFile(sessionPath, changed);
      await assert.rejects(verifyDist(copy), /Missing shipped asset: \/engine\/wrong-version\/train_worker\.mjs/);
    }
  });

  await t.test("rejects a missing parent-relative import", async () => {
    const copy = join(root, "missing-parent-import");
    await cp(dist, copy, { recursive: true });
    const asset = (await readdir(join(copy, "assets"))).find((path) => path.endsWith(".js"));
    assert(asset);
    await appendRuntimeImport(copy, `assets/${asset}`, "../missing-parent.mjs");
    await assert.rejects(verifyDist(copy), /Missing shipped asset: \/missing-parent\.mjs/);
  });

  await t.test("rejects a parent-relative import that escapes dist root", async () => {
    const copy = join(root, "escaping-parent-import");
    await cp(dist, copy, { recursive: true });
    await appendRuntimeImport(copy, "tactical_trainer.mjs", "../outside.mjs");
    await assert.rejects(verifyDist(copy), /Asset reference escapes dist root: \.\.\/outside\.mjs/);
  });

  await t.test("rejects a missing Vite lazy CSS chunk", async () => {
    const copy = join(root, "missing-lazy-css");
    await cp(dist, copy, { recursive: true });
    const css = (await readdir(join(copy, "assets"))).find((path) => /^PairedEvaluation-.*\.css$/.test(path));
    assert(css, "expected the Vite lazy CSS chunk");
    await rm(join(copy, "assets", css));
    await assert.rejects(verifyDist(copy), /Missing shipped asset: \/assets\/PairedEvaluation-[^/]+\.css/);
  });

  await t.test("rejects digest-matching WASM that cannot initialize", async () => {
    const copy = join(root, "invalid-wasm");
    await cp(dist, copy, { recursive: true });
    const path = join(copy, "rust_wasm/spire_wasm_bg.wasm");
    const invalid = Buffer.from("0061736d01000000", "hex");
    await writeFile(path, invalid);
    const versionPath = join(copy, "engine-version.json");
    const version = JSON.parse(await readFile(versionPath, "utf8"));
    version.rust_wasm_sha256 = createHash("sha256").update(invalid).digest("hex");
    const updated = JSON.stringify(version);
    await writeFile(versionPath, updated);
    const pinned = join(copy, "engine", version.engine_version);
    await writeFile(join(pinned, "engine-version.json"), updated);
    await writeFile(join(pinned, "rust_wasm/spire_wasm_bg.wasm"), invalid);
    await assert.rejects(verifyDist(copy), /wasm\.__wbindgen_start is not a function/);
  });

  await t.test("rejects a missing generated WASM export", async () => {
    const copy = join(root, "missing-export");
    await cp(dist, copy, { recursive: true });
    const glue = "export default function init() {};";
    await writeFile(join(copy, "rust_wasm/spire_wasm.js"), glue);
    const version = JSON.parse(await readFile(join(copy, "engine-version.json"), "utf8")).engine_version;
    await writeFile(join(copy, "engine", version, "rust_wasm/spire_wasm.js"), glue);
    await assert.rejects(verifyDist(copy), /Generated spire_wasm exports must match production named imports/);
  });

  await t.test("rejects an unreferenced generated WASM export", async () => {
    const copy = join(root, "extra-export");
    await cp(dist, copy, { recursive: true });
    const gluePath = join(copy, "rust_wasm/spire_wasm.js");
    const glue = await readFile(gluePath, "utf8");
    const changed = `${glue}\nexport function unreferenced_test_export() {}\n`;
    await writeFile(gluePath, changed);
    const version = JSON.parse(await readFile(join(copy, "engine-version.json"), "utf8")).engine_version;
    await writeFile(join(copy, "engine", version, "rust_wasm/spire_wasm.js"), changed);
    await assert.rejects(verifyDist(copy), /Generated spire_wasm exports must match production named imports/);
  });
});

async function updatePinned(dist, version, update) {
  const path = join(dist, "control-sw.js");
  const source = await readFile(path, "utf8");
  const pinned = JSON.parse(source.match(/const pinned = (\[[^;]+\]);/)[1]);
  const replacement = `const pinned = ${JSON.stringify(update(pinned))};`;
  await writeFile(path, source.replace(/const pinned = \[[^;]+\];/, replacement));
}

async function appendRuntimeImport(dist, path, specifier) {
  const version = JSON.parse(await readFile(join(dist, "engine-version.json"), "utf8")).engine_version;
  const file = join(dist, path);
  const source = await readFile(file, "utf8");
  await writeFile(file, `${source}\nimport ${JSON.stringify(specifier)};\n`);
  const pinned = join(dist, "engine", version, path);
  try {
    await readFile(pinned);
    await writeFile(pinned, `${source}\nimport ${JSON.stringify(specifier)};\n`);
  } catch {}
}

async function verifyViteConfig(config) {
  const { server, preview, build, plugins } = config;
  for (const section of [server, preview]) {
    assert.equal(section.headers["Cross-Origin-Opener-Policy"], "same-origin");
    assert.equal(section.headers["Cross-Origin-Embedder-Policy"], "require-corp");
  }
  assert.deepEqual(Object.keys(build.rollupOptions.input).sort(), ["controller", "index", "observer"]);
  const plugin = plugins.find(({ name }) => name === "swarm-shell");
  assert(plugin?.configureServer && plugin.writeBundle, "Vite must install static shell handling");
  let middleware;
  plugin.configureServer({ middlewares: { use(handler) { middleware = handler; } } });
  for (const page of ["/control.html", "/swarm.html"]) {
    const request = { url: page };
    middleware(request, {}, () => {});
    assert.equal(request.url, "/index.html", `Vite must serve index.html for ${page}`);
  }
  let served;
  const staticPath = `/${staticShellAssets[0]}`;
  middleware({ url: staticPath }, { setHeader() {}, end(body) { served = body; } }, () => assert.fail(`Vite did not serve ${staticPath}`));
  assert(served?.length, `Vite must serve static shell asset ${staticPath}`);
  const output = await mkdtemp(join(tmpdir(), "spire-vite-assets-"));
  try {
    await writeFile(join(output, "index.html"), "<html></html>");
    await plugin.writeBundle({ dir: output });
    for (const path of ["control.html", "swarm.html", ...staticShellAssets]) assert((await readFile(join(output, path))).length, `Vite must write ${path}`);
  } finally { await rm(output, { recursive: true, force: true }); }
  const proxy = Object.keys(server.proxy).map((pattern) => new RegExp(pattern));
  const matches = (path) => proxy.some((pattern) => pattern.test(path));
  for (const asset of shippedRuntimeAssets) {
    assert(matches(`/${asset}`), `Vite proxy misses /${asset}`);
    assert(matches(`/${asset}?v=1`), `Vite proxy misses /${asset}?v=1`);
    assert(matches(`/engine/test/${asset}`), `Vite proxy misses /engine/test/${asset}`);
  }
  for (const path of ["/out/index.mjs", "/engine/test/out/index.mjs", "/rust_wasm/spire_wasm.js"]) assert(matches(path), `Vite proxy misses ${path}`);
  for (const path of ["/index.html", "/control.html", "/swarm.html", "/observer.html", "/controller.html", "/assets/index.js"]) assert(!matches(path), `Vite proxy unexpectedly matches ${path}`);
}
