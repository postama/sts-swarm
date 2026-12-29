import assert from "node:assert/strict";
import { createHash } from "node:crypto";
import { readFile } from "node:fs/promises";
import { dirname, join, posix } from "node:path";
import { pathToFileURL } from "node:url";
import { shippedRuntimeAssets, staticShellAssets, cookedAssets } from "./hosting.mjs";

const pages = ["index.html", "control.html", "swarm.html", "observer.html", "controller.html"];
let verifySequence = 0;
const local = (value) => value.startsWith("/") && !value.startsWith("//") ? value.slice(1) : null;
const refs = (source) => [...source.matchAll(/(?:src|href|poster)=["']([^"']+)["']/gi)].map(([, value]) => value);

async function exists(root, path) {
  try { return await readFile(join(root, path)); } catch { return null; }
}

function moduleRefs(source) {
  const found = [];
  for (const match of source.matchAll(/(?:\b(?:import|export)\s+(?:[\s\S]*?\s+from\s*)?|\bimport\s*\()(["'])([^"']+)\1/g)) found.push(match[2]);
  for (const match of source.matchAll(/\bimport\s*\(\s*\x60([^\x60]+)\x60/g)) found.push(match[1]);
  for (const match of source.matchAll(/\bnew\s+Worker\(\s*(["'])([^"']+)\1/g)) found.push(match[2]);
  for (const match of source.matchAll(/\bnew\s+Worker\(\s*\x60([^\x60]+)\x60/g)) found.push(match[1]);
  for (const match of source.matchAll(/\bnew\s+URL\(\s*["']([^"']+)["']\s*,\s*import\.meta\.url/g)) found.push(match[1]);
  for (const match of source.matchAll(/\bnew\s+URL\(\s*\x60([^\x60]+)\x60\s*,\s*import\.meta\.url/g)) found.push(match[1]);
  return found;
}

function engineRefs(source) {
  return [...source.matchAll(/(["'\x60])(\/engine\/(?:\$\{[^}]*\}|[^"'\x60?#\s])+)(?=[?#]|\1)/g)].map(([, , reference]) => reference);
}

function runtimeRefs(source, assets) {
  return assets.filter((asset) => new RegExp("[\\\"'\\x60]/" + asset.replaceAll(".", "\\.") + "(?=[\\\"'\\x60?])").test(source));
}

function resolveRef(reference, from, engineVersion) {
  const engine = reference.match(/^\/engine\/([^/]+)\/(.+)$/);
  if (engine && (engine[1].includes("${") || engine[1] === engineVersion)) return posix.normalize(engine[2].replace(/\$\{[^}]*\}/g, ""));
  if (engine) return posix.normalize(`engine/${engine[1]}/${engine[2]}`);
  const ref = reference.replace(/\$\{[^}]*\}/g, "");
  if (ref.startsWith("/")) return posix.normalize(ref.slice(1));
  if (ref.startsWith("./") || ref.startsWith("../")) return posix.normalize(posix.join(dirname(from), ref));
  return null;
}

function viteMapDepsRefs(source) {
  const start = source.indexOf("__vite__mapDeps");
  if (start < 0) return [];
  const declaration = source.slice(start).match(/\b\w+\.f\s*=\s*\[/);
  if (!declaration) return [];
  const arrayStart = start + declaration.index + declaration[0].length;
  const arrayEnd = source.indexOf("]", arrayStart);
  if (arrayEnd < 0) return [];
  return [...source.slice(arrayStart, arrayEnd).matchAll(/["'](assets\/[^"']+)["']/g)].map(([, path]) => path);
}

function headerRule(headers, path) {
  const lines = headers.split(/\r?\n/);
  const start = lines.indexOf(path);
  if (start < 0) return "";
  const directives = [];
  for (const line of lines.slice(start + 1)) {
    if (!line.trim() || !/^\s/.test(line)) break;
    directives.push(line);
  }
  return directives.join("\n");
}

export async function verifyDist(dist, { runtimeAssets = shippedRuntimeAssets, shellAssets = staticShellAssets } = {}) {
  const cooked = await cookedAssets();
  const inventoryRuntime = runtimeAssets.filter((path) => path !== "engine-version.json");
  const version = JSON.parse(await readFile(join(dist, "engine-version.json"), "utf8"));
  const engineVersion = version.engine_version;
  const reached = new Set();
  const pending = [];
  const queue = async (path) => {
    const normalized = posix.normalize(path);
    assert(normalized !== ".." && !normalized.startsWith("../"), `Asset reference escapes dist root: ${path}`);
    if (!normalized || reached.has(normalized)) return;
    const bytes = await exists(dist, normalized);
    assert(bytes, `Missing shipped asset: /${normalized}`);
    reached.add(normalized);
    if (/\.(?:mjs|js|css)$/.test(normalized) && normalized !== "rust_wasm/spire_wasm.js" && normalized !== "control-sw.js") pending.push([normalized, bytes.toString("utf8")]);
  };
  for (const page of pages) {
    const html = await exists(dist, page);
    assert(html, `Missing production page: /${page}`);
    for (const ref of refs(html.toString("utf8"))) if (local(ref)) await queue(local(ref));
  }
  for (const path of shellAssets) await queue(path);
  const manifest = JSON.parse(await readFile(join(dist, "manifest.webmanifest"), "utf8"));
  for (const icon of manifest.icons ?? []) {
    const path = resolveRef(icon.src, "manifest.webmanifest", engineVersion);
    if (path) await queue(path);
  }

  const runtimeReached = new Set();
  while (pending.length) {
    const [from, source] = pending.pop();
    for (const specifier of moduleRefs(source)) {
      const path = resolveRef(specifier.split(/[?#]/)[0], from, engineVersion);
      if (path) {
        if (inventoryRuntime.includes(path)) runtimeReached.add(path);
        await queue(path);
      }
    }
    for (const reference of engineRefs(source)) {
      const path = resolveRef(reference, from, engineVersion);
      if (!path) continue;
      if (inventoryRuntime.includes(path)) runtimeReached.add(path);
      await queue(path);
    }
    for (const asset of runtimeRefs(source, inventoryRuntime)) {
      runtimeReached.add(asset);
      await queue(asset);
    }
    for (const asset of viteMapDepsRefs(source)) await queue(asset);
    if (from.endsWith(".css")) for (const match of source.matchAll(/url\(["']?([^"')]+)["']?\)/g)) {
      const path = match[1].split(/[?#]/)[0];
      if (!/^(?:data:|https?:|#)/.test(path)) await queue(path.startsWith("/") ? path.slice(1) : posix.normalize(posix.join(dirname(from), path)));
    }
  }

  for (const asset of runtimeAssets) {
    const root = await exists(dist, asset);
    const pinned = await exists(dist, join("engine", engineVersion, asset));
    assert(root, `Missing shipped asset: /${asset}`);
    assert(pinned, `Missing pinned runtime asset: /engine/${engineVersion}/${asset}`);
    assert(root.equals(pinned), `Root and pinned runtime asset differ: ${asset}`);
    if (asset !== "engine-version.json") {
      assert(runtimeReached.has(asset), `Unreferenced runtime asset: ${asset}`);
    }
  }
  for (const asset of cooked) {
    const root = await exists(dist, asset);
    const pinned = await exists(dist, join("engine", engineVersion, asset));
    assert(root, `Missing cooked Popcorn asset: /${asset}`);
    assert(pinned, `Missing pinned cooked Popcorn asset: /engine/${engineVersion}/${asset}`);
    assert(root.equals(pinned), `Root and pinned cooked Popcorn asset differ: ${asset}`);
  }
  assert.deepEqual([...runtimeReached].sort(), inventoryRuntime.sort(), "Production runtime dependencies must match shippedRuntimeAssets");

  const wasm = await readFile(join(dist, "rust_wasm/spire_wasm_bg.wasm"));
  assert.equal(createHash("sha256").update(wasm).digest("hex"), version.rust_wasm_sha256, "Generated WASM hash differs from engine-version.json");
  const gluePath = pathToFileURL(join(dist, "rust_wasm/spire_wasm.js")).href;
  const glue = await import(`${gluePath}?verify=${++verifySequence}`);
  assert.equal(typeof glue.default, "function", "spire_wasm default init export must be a function");
  await glue.default({ module_or_path: wasm });
  const exports = Object.keys(glue).filter((name) => !["default", "initSync"].includes(name));
  assert(exports.every((name) => typeof glue[name] === "function"), "Every generated spire_wasm export must be a function");
  const imports = new Set();
  for (const path of runtimeReached) {
    if (!/\.(?:mjs|js)$/.test(path)) continue;
    const source = (await readFile(join(dist, path))).toString("utf8");
    for (const match of source.matchAll(/\bimport\s+([^;]*?)\s+from\s*["']([^"']*spire_wasm\.js)["']/gs)) {
      assert(!/\*\s+as\s+\w+/.test(match[1]), "Unsupported namespace import from spire_wasm.js: " + match[1]);
      for (const names of match[1].matchAll(/\{([^}]*)\}/g)) for (const item of names[1].split(",")) {
        const name = item.trim().split(/\s+as\s+/)[0];
        if (name) imports.add(name);
      }
    }
  }
  assert(imports.size > 0, "No named imports from spire_wasm.js found in production runtime modules");
  assert.deepEqual([...imports].sort(), [...exports].sort(), "Generated spire_wasm exports must match production named imports");

  const headers = await readFile(join(dist, "_headers"), "utf8");
  assert.match(headers, /Cross-Origin-Opener-Policy:\s*same-origin/);
  assert.match(headers, /Cross-Origin-Embedder-Policy:\s*require-corp/);
  assert.match(headerRule(headers, "/engine/*"), /^\s+Cache-Control:\s*public, max-age=31536000, immutable$/m);
  assert.match(headerRule(headers, "/engine/:version/out/*"), /^\s+! Cache-Control\s*\n\s+Cache-Control:\s*public, max-age=0, must-revalidate$/m, "Missing cooked asset revalidation headers");
  assert.match(headerRule(headers, "/engine/:version/out/otp/lib/*"), /^\s+! Cache-Control\s*\n\s+Cache-Control:\s*public, max-age=31536000, immutable$/m, "Missing content-hashed bundle cache headers");
  const sw = await readFile(join(dist, "control-sw.js"), "utf8");
  const shell = JSON.parse(sw.match(/const shell = (\[[^;]+\]);/)[1]);
  const pinned = JSON.parse(sw.match(/const pinned = (\[[^;]+\]);/)[1]);
  for (const path of shell) assert(await exists(dist, path.slice(1)), `Service worker shell asset is missing: ${path}`);
  assert(await exists(dist, "control-sw.js"), "Missing /control-sw.js");
  assert(shell.includes("/observer.html") && shell.includes(`/engine/${engineVersion}/control_vm.mjs`), "Service worker must precache shell and pinned observer boot assets");
  assert(!shell.some((path) => path === "/control_vm.mjs" || path.startsWith("/out/")), "Service worker must not precache unpinned observer boot assets");
  assert.deepEqual(pinned.sort(), runtimeAssets.map((path) => `/engine/${engineVersion}/${path}`).sort());
  assert(!shell.some((path) => /(?:train_worker|spire_wasm)/.test(path)), "Service worker shell must not precache compute or WASM assets");
  for (const path of cooked) assert(shell.includes(`/engine/${engineVersion}/${path}`), `Service worker is missing pinned cooked observer boot asset: ${path}`);
}
