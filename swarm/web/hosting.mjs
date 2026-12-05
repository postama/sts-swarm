import { spawnSync } from "node:child_process";
import { once } from "node:events";
import { mkdtemp, readdir, readFile, rm } from "node:fs/promises";
import { createServer } from "node:http";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { gzipSync } from "node:zlib";

const web = import.meta.dirname;
const swarm = join(web, "..");

export function mix(...args) {
  const result = spawnSync("mix", args, {
    cwd: swarm,
    env: { ...process.env, MIX_ENV: "prod", MIX_OS_CONCURRENCY_LOCK: "0" },
    stdio: "inherit",
  });
  if (result.error) throw result.error;
  if (result.status !== 0) throw new Error(`mix ${args[0]} failed`);
}

export const tacticalAssets = [
  "blobs.mjs", "tactical_experience.mjs", "tactical_experience_worker.mjs", "model_runtime.mjs",
  "run_model.mjs", "tactical_trainer.mjs", "browser_model.mjs", "train_worker.mjs",
];
export const ortAssets = [
  "ort.webgpu.min.mjs", "ort.wasm.min.mjs",
  ...["", ".jsep", ".jspi"].flatMap((variant) =>
    ["mjs", "wasm"].map((extension) => `ort-wasm-simd-threaded${variant}.${extension}`)),
];
export const ortDist = join(web, "node_modules/onnxruntime-web/dist");

const contentTypes = {
  mjs: "text/javascript", js: "text/javascript", html: "text/html", json: "application/json",
  css: "text/css", webmanifest: "application/manifest+json", png: "image/png",
  wasm: "application/wasm", tar: "application/x-tar", onnx: "application/octet-stream",
  bin: "application/octet-stream", txt: "text/plain",
};

export async function loadSwarmAssets(skipCook) {
  const scratch = await mkdtemp(join(tmpdir(), "spire-web-"));
  const dist = join(scratch, "dist");
  try {
    const result = spawnSync(process.execPath, [
      join(web, "build_deploy.mjs"), "--out-dir", dist, ...(skipCook ? ["--skip-build"] : []),
    ], { cwd: swarm, stdio: "inherit" });
    if (result.error) throw result.error;
    if (result.status !== 0) throw new Error("Swarm deployment build failed");

    const paths = await readdir(dist, { recursive: true });
    const files = new Map(await Promise.all(paths.flatMap((path) => {
      const type = contentTypes[path.split(".").at(-1)];
      if (!type) return [];
      return [readFile(join(dist, path)).then((raw) => [`/${path}`, { raw, type }])];
    })));
    files.set("/", files.get("/index.html"));
    return files;
  } finally {
    await rm(scratch, { recursive: true, force: true });
  }
}

const manifestPath = "out/otp/manifest.json";

export async function cookedAssets() {
  const manifest = JSON.parse(await readFile(join(web, manifestPath), "utf8"));
  return [
    "out/index.mjs", "out/worker.mjs", "out/beam.emu.mjs", "out/beam.wasm", manifestPath,
    ...Object.values(manifest.bundles).map(({ tar }) => `out/otp/${tar}`),
  ];
}

export async function loadAssets(pageFiles, index) {
  const cooked = await cookedAssets();
  const files = new Map();
  const sizes = [];
  for (const path of [...cooked, ...pageFiles]) {
    const raw = await readFile(join(web, path));
    const gzip = cooked.includes(path) && path !== manifestPath
      ? await readFile(join(web, `${path}.gz`))
      : gzipSync(raw);
    const extension = path.split(".").at(-1);
    const type = contentTypes[extension];
    files.set(`/${path}`, { type, raw, gzip });
    if (cooked.includes(path)) {
      sizes.push({ path, rawBytes: raw.length, gzipBytes: gzip.length });
    }
  }

  const bundle = {
    rawBytes: sizes.reduce((total, asset) => total + asset.rawBytes, 0),
    gzipBytes: sizes.reduce((total, asset) => total + asset.gzipBytes, 0),
    assets: sizes,
  };
  const raw = Buffer.from(JSON.stringify(bundle));
  files.set("/bundle.json", { type: "application/json", raw, gzip: gzipSync(raw) });
  files.set("/", files.get(`/${index}`));
  return files;
}

async function readReport(request) {
  const chunks = [];
  let size = 0;
  for await (const chunk of request) {
    size += chunk.length;
    if (size > 64 * 1024) throw new Error("Browser report exceeds 64 KiB");
    chunks.push(chunk);
  }
  return JSON.parse(Buffer.concat(chunks));
}

export async function serve(files, {
  receiveReport, host = "127.0.0.1", port = 0, attach, handleRequest,
} = {}) {
  let origin;
  const server = createServer(async (request, response) => {
    response.setHeader("Cross-Origin-Opener-Policy", "same-origin");
    response.setHeader("Cross-Origin-Embedder-Policy", "require-corp");

    if (await handleRequest?.(request, response)) return;
    const path = new URL(request.url, origin).pathname;
    if (receiveReport && path === "/report" && request.method === "POST" &&
        request.headers.origin === origin) {
      try {
        const report = await readReport(request);
        response.writeHead(204).end();
        receiveReport(report);
      } catch (error) {
        response.writeHead(400).end(String(error));
      }
      return;
    }

    const asset = files.get(path);
    if (request.method !== "GET" || !asset) {
      response.writeHead(404).end();
      return;
    }

    const gzip = asset.gzip && request.headers["accept-encoding"]?.split(/,\s*/).includes("gzip");
    const body = gzip ? asset.gzip : asset.raw;
    response.setHeader("Vary", "Accept-Encoding");
    if (gzip) response.setHeader("Content-Encoding", "gzip");
    if (path.startsWith("/out/")) response.setHeader("Cache-Control", "max-age=3600");
    response.writeHead(200, { "Content-Type": asset.type, "Content-Length": body.length });
    response.end(body);
  });

  const relay = attach?.(server);
  server.listen(port, host);
  await once(server, "listening");
  origin = `http://${host}:${server.address().port}`;
  return { server, origin, relay };
}
