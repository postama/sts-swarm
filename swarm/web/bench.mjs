import { spawn, spawnSync } from "node:child_process";
import { once } from "node:events";
import { mkdtemp, readFile, rm, writeFile } from "node:fs/promises";
import { createServer } from "node:http";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { parseArgs } from "node:util";
import { gzipSync } from "node:zlib";

const web = import.meta.dirname;
const swarm = join(web, "..");
const { values: options } = parseArgs({
  options: {
    headless: { type: "boolean" },
    "skip-build": { type: "boolean" },
    chrome: { type: "string" },
    chunks: { type: "string", default: "32" },
  },
});

function mix(...args) {
  const result = spawnSync("mix", args, {
    cwd: swarm,
    env: { ...process.env, MIX_ENV: "prod", MIX_OS_CONCURRENCY_LOCK: "0" },
    stdio: "inherit",
  });
  if (result.error) throw result.error;
  if (result.status !== 0) throw new Error(`mix ${args[0]} failed`);
}

async function loadAssets() {
  const manifestPath = "out/otp/manifest.json";
  const manifest = JSON.parse(await readFile(join(web, manifestPath), "utf8"));
  const cooked = [
    "out/index.mjs", "out/worker.mjs", "out/beam.emu.mjs", "out/beam.wasm", manifestPath,
    ...Object.values(manifest.bundles).map(({ tar }) => `out/otp/${tar}`),
  ];
  const files = new Map();
  const sizes = [];
  for (const path of [...cooked, "index.html", "benchmark.mjs", "native.json"]) {
    const raw = await readFile(join(web, path));
    const gzip = cooked.includes(path) && path !== manifestPath
      ? await readFile(join(web, `${path}.gz`))
      : gzipSync(raw);
    const extension = path.split(".").at(-1);
    const type = {
      mjs: "text/javascript", html: "text/html", json: "application/json",
      wasm: "application/wasm", tar: "application/x-tar",
    }[extension];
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
  files.set("/", files.get("/index.html"));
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

async function serve(files, receiveReport) {
  let origin;
  const server = createServer(async (request, response) => {
    response.setHeader("Cross-Origin-Opener-Policy", "same-origin");
    response.setHeader("Cross-Origin-Embedder-Policy", "require-corp");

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

    const gzip = request.headers["accept-encoding"]?.split(/,\s*/).includes("gzip");
    const body = gzip ? asset.gzip : asset.raw;
    response.setHeader("Vary", "Accept-Encoding");
    if (gzip) response.setHeader("Content-Encoding", "gzip");
    if (path.startsWith("/out/")) response.setHeader("Cache-Control", "max-age=3600");
    response.writeHead(200, { "Content-Type": asset.type, "Content-Length": body.length });
    response.end(body);
  });

  server.listen(0, "127.0.0.1");
  await once(server, "listening");
  origin = `http://127.0.0.1:${server.address().port}`;
  return { server, origin };
}

async function headless(origin, report) {
  const executable = options.chrome ?? process.env.CHROME_BIN ??
    (process.platform === "darwin"
      ? "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome"
      : "chromium");
  const profile = await mkdtemp(join(tmpdir(), "spire-swarm-chrome-"));
  const chrome = spawn(executable, [
    "--headless", `--user-data-dir=${profile}`, "--no-first-run",
    "--disable-background-networking", "--disable-component-update", "--disable-sync",
    `${origin}/?autorun=1`,
  ], { stdio: ["ignore", "ignore", "inherit"] });
  const closed = once(chrome, "close");
  const timeout = AbortSignal.timeout(15 * 60_000);
  let result;

  try {
    result = await Promise.race([
      report,
      closed.then(([code]) => { throw new Error(`Chrome exited before reporting (code ${code})`); }),
      once(timeout, "abort").then(() => { throw new Error("Browser benchmark timed out"); }),
    ]);
  } finally {
    if (chrome.pid && chrome.exitCode === null) chrome.kill();
    await closed.catch(() => {});
    await rm(profile, { recursive: true, force: true });
  }

  await writeFile(join(web, "browser-report.json"), JSON.stringify(result, null, 2) + "\n");
  if (result.error) throw new Error(result.error);

  console.log(`Cooked bundle: ${result.bundle.rawBytes} raw bytes, ${result.bundle.gzipBytes} gzip bytes`);
  console.table(result.rows.map((row) => ({
    workload: row.kind, workers: row.workers, bootMs: Math.round(row.bootMs),
    browserSimsSec: row.simsPerSec.toFixed(2), browserScaling: row.scaling.toFixed(2),
    nativeSimsSec: row.native.sims_per_sec.toFixed(2), matchedChunks: row.matchedChunks,
  })));
}

if (!options["skip-build"]) {
  mix("popcorn.cook", "--out-dir", "web/out");
  mix("spire_swarm.bench", "--chunks", options.chunks, "--out", "web/native.json");
}

const { promise: report, resolve } = Promise.withResolvers();
const { server, origin } = await serve(await loadAssets(), options.headless ? resolve : null);
console.log(`Benchmark available at ${origin}`);
if (options.headless) {
  try {
    await headless(origin, report);
  } finally {
    server.closeAllConnections();
    server.close();
  }
}
