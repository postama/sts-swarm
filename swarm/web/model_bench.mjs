import { spawnSync } from "node:child_process";
import { createHash } from "node:crypto";
import { mkdtemp, readFile, rm, writeFile } from "node:fs/promises";
import { tmpdir } from "node:os";
import { basename, join, resolve } from "node:path";
import { parseArgs } from "node:util";
import { gzipSync } from "node:zlib";
import { withChrome } from "./chrome.mjs";
import { loadAssets, mix, serve } from "./hosting.mjs";

const web = import.meta.dirname;
const ml = resolve(web, "../../ml");
const checkpoint = "1e4aa395334a59245cd79e8def280999f6359a6144a6446faa8fbce7d6a15d6e";

const { values: options } = parseArgs({
  options: {
    headless: { type: "boolean" },
    chrome: { type: "string" },
    bundle: { type: "string" },
    checkpoint: { type: "string", default: checkpoint },
    limit: { type: "string", default: "120" },
    "skip-cook": { type: "boolean" },
    "skip-native": { type: "boolean" },
    "wasm-only": { type: "boolean" },
  },
});
const limit = Number(options.limit);
if (!Number.isSafeInteger(limit) || limit <= 0) throw new Error("--limit must be a positive integer");

function mlMix(args, capture = false) {
  const result = spawnSync("mix", args, {
    cwd: ml,
    env: { ...process.env, MIX_ENV: "accelerated", MIX_OS_CONCURRENCY_LOCK: "0" },
    encoding: "utf8",
    stdio: ["ignore", capture ? "pipe" : "inherit", "inherit"],
  });
  if (result.error) throw result.error;
  if (result.status !== 0) throw new Error(`ML mix ${args[0]} failed`);
  return result.stdout;
}

function exportModel(root) {
  const output = mlMix(["spire.export", "--checkpoint", options.checkpoint, "--out", root], true);
  const line = output.split("\n").find((line) => line.startsWith("Tactical bundle "));
  if (!line) throw new Error(output);
  console.log(line);
  return line.slice("Tactical bundle ".length);
}

const hash = (data) => createHash("sha256").update(data).digest("hex");

function asset(files, url, raw, type) {
  files.set(url, { raw, gzip: gzipSync(raw), type });
}

async function assets(bundle) {
  const files = await loadAssets(
    ["model_bench.html", "model_bench_worker.mjs", "model_runtime.mjs"], "model_bench.html",
  );

  const entries = [
    ["model.onnx", "application/octet-stream"],
    ["schema.json", "application/json"],
    ["parity_fixtures.json", "application/json"],
    ["weights.bin", "application/octet-stream"],

  ];
  const digests = [];
  for (const [filename, type] of entries) {
    const raw = await readFile(join(bundle, filename)).catch((error) => {
      if (filename === "weights.bin" && error.code === "ENOENT") return undefined;
      throw error;
    });
    if (!raw) continue;
    digests.push(`${filename} ${hash(raw)}\n`);
    asset(files, `/${filename}`, raw, type);
  }
  if (basename(bundle) !== hash(digests.join(""))) throw new Error("Tactical bundle digest mismatch");

  const ort = join(web, "node_modules/onnxruntime-web/dist");
  const runtimeAssets = ["ort.webgpu.min.mjs", "ort.wasm.min.mjs",
    ...["", ".asyncify", ".jspi"].flatMap((variant) =>
      ["mjs", "wasm"].map((extension) => `ort-wasm-simd-threaded${variant}.${extension}`))];
  for (const name of runtimeAssets) {
    const type = name.endsWith(".wasm") ? "application/wasm" : "text/javascript";
    asset(files, `/ort/${name}`, await readFile(join(ort, name)), type);
  }
  return files;
}

function summary(report) {
  return [report.native, report.wasm, report.webgpu].filter((run) => run?.scenarios).flatMap((run) =>
    [0, 4, 8].map((simulations) => {
      const group = run.scenarios.filter((row) => row.simulations === simulations);
      const sum = (key) => group.reduce((total, row) => total + (row.timings[key] ?? 0), 0);
      const wall = sum("wall_ms");
      const rules = sum("rules_ms");
      const inference = sum("inference_ms");
      const bridge = run === report.native ? 0 : sum("callback_ms") - inference - sum("js_encoding_ms");
      const encoding = sum("encoding_ms");
      return {
        runtime: run.provider, simulations, wins: group.filter((row) => row.won).length,
        truncated: group.filter((row) => row.truncated).length,
        decisions: group.reduce((total, row) => total + row.decisions, 0),
        calls: sum("inference_calls"), wall_ms: Math.round(wall),
        rules_ms: Math.round(rules), encoding_ms: Math.round(encoding), bridge_ms: Math.round(bridge),
        inference_ms: Math.round(inference),
        search_runner_ms: Math.round(wall - rules - encoding - bridge - inference),
      };
    }),
  );
}

function matchingReplays(left, right) {
  if (left.length !== right.length) throw new Error("Cannot compare mismatched workload sizes");
  return left.filter((row, i) => row.combat_sha256 === right[i].combat_sha256).length;
}

function batchSummary(report) {
  return [report.wasm, report.webgpu].filter((run) => run?.searchBatch).map((run) => {
    const serial = run.scenarios.filter((row) => row.simulations === 8);
    if (report.native) {
      run.nativeReplayMatches = matchingReplays(run.scenarios, report.native.scenarios);
    }
    return {
      runtime: run.provider,
      serial_calls: serial.reduce((total, row) => total + (row.timings.inference_calls ?? 0), 0),
      batched_calls: run.searchBatch.timings.inference_calls,
      serial_ms: Math.round(serial.reduce((total, row) => total + row.timings.wall_ms, 0)),
      batched_ms: Math.round(run.searchBatch.timings.wall_ms),
      matching_replays: matchingReplays(serial, run.searchBatch.results),
    };
  });
}

const scratch = await mkdtemp(join(tmpdir(), "spire-model-bench-"));
try {
  const bundle = options.bundle ? resolve(options.bundle) : exportModel(scratch);
  if (!options["skip-cook"]) mix("popcorn.cook", "--out-dir", "web/out");
  const files = await assets(bundle);
  const nativePath = join(scratch, "native.json");
  let native = null;
  if (!options["skip-native"]) {
    mlMix(["run", join(web, "model_bench_native.exs"), bundle, String(limit), nativePath]);
    native = JSON.parse(await readFile(nativePath, "utf8"));
  }

  const { server, origin } = await serve(files);
  try {
    const url = `${origin}/?limit=${limit}&webgpu=${options["wasm-only"] ? "0" : "1"}`;
    if (!options.headless) {
      console.log(`Tactical benchmark available at ${url}`);
      await new Promise((resolve) => process.once("SIGINT", resolve));
    } else {
      console.log("Running the Tactical ONNX benchmark in headless Chrome");
      const { browser, result, error } = await withChrome(options.chrome, async (devtools, browser) => {
        const tab = await devtools.open(url);
        const report = await devtools.evaluate(tab.sessionId, "window.modelBenchmark");
        return { browser, ...report };
      });
      if (error) throw new Error(error);
      const report = { ...result, bundle: basename(bundle), browser: browser.product, native };
      report.summary = summary(report);
      report.batchSummary = batchSummary(report);
      await writeFile(join(web, "model-report.json"), JSON.stringify(report, null, 2) + "\n");
      console.table(report.summary);
      console.table([report.native, report.wasm, report.webgpu].filter((run) => run?.micro)
        .flatMap((run) => run.micro.map((row) => ({ runtime: run.provider, ...row }))));
      console.table(report.batchSummary);
      for (const backend of [report.wasm, report.webgpu].filter(Boolean)) {
        console.log(backend.fallback ?? `${backend.provider} bridged parity`, backend.bridge ?? backend.direct);
      }
    }
  } finally {
    server.closeAllConnections();
    server.close();
  }
} finally {
  await rm(scratch, { recursive: true, force: true });
}
