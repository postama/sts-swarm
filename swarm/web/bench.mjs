import { spawn } from "node:child_process";
import { once } from "node:events";
import { mkdtemp, rm, writeFile } from "node:fs/promises";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { parseArgs } from "node:util";
import { loadAssets, mix, serve } from "./hosting.mjs";

const web = import.meta.dirname;
const { values: options } = parseArgs({
  options: {
    headless: { type: "boolean" },
    "skip-build": { type: "boolean" },
    chrome: { type: "string" },
    chunks: { type: "string", default: "32" },
  },
});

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
const files = await loadAssets(["index.html", "benchmark.mjs", "worker_pool.mjs", "native.json"], "index.html");
const { server, origin } = await serve(files, { receiveReport: options.headless ? resolve : null });
console.log(`Benchmark available at ${origin}`);
if (options.headless) {
  try {
    await headless(origin, report);
  } finally {
    server.closeAllConnections();
    server.close();
  }
}
