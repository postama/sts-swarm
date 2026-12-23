import { mkdir, readFile, readdir, writeFile } from "node:fs/promises";
import { createHash } from "node:crypto";
import { cpus } from "node:os";
import { basename, join } from "node:path";
import { parseArgs } from "node:util";
import { waitFor, withChrome } from "./chrome.mjs";
import { serve } from "./hosting.mjs";

const { positionals, values } = parseArgs({ allowPositionals: true, options: {
  chrome: { type: "string" },
  output: { type: "string" },
  check: { type: "boolean", default: false },
  "budget-ms": { type: "string" },
  updates: { type: "string" },
  backend: { type: "string" },
  "checkpoint-dir": { type: "string" },
} });
if (!positionals.length) throw new Error("Provide one or more saved training workload JSON files");
const budgetMs = values["budget-ms"] === undefined ? undefined : Number(values["budget-ms"]);
const updates = values.updates === undefined ? undefined : Number(values.updates);
const limit = budgetMs ?? updates;
const limited = limit !== undefined;
const checkpointDir = values["checkpoint-dir"];
if (limited && ((budgetMs !== undefined && updates !== undefined) ||
    !Number.isSafeInteger(limit) || limit < 1 ||
    !checkpointDir || values.check || positionals.length !== 1)) {
  throw new Error("Use one positive --budget-ms or --updates with --checkpoint-dir and one workload");
}
if (values.backend && (!limited || !["fourWorkers", "webgpu"].includes(values.backend))) {
  throw new Error("--backend selects fourWorkers or webgpu for a limited fit");
}
if (limited) await mkdir(checkpointDir, { recursive: true });

const web = new URL("./", import.meta.url);
const files = new Map();
for (const directory of ["./", "bench/"]) {
  for (const file of await readdir(new URL(directory, web))) {
    if (!file.endsWith(".mjs") && !file.endsWith(".wgsl")) continue;
    const path = new URL(directory + file, web);
    files.set(path.pathname.slice(web.pathname.length - 1), {
      raw: await readFile(path),
      type: file.endsWith(".mjs") ? "text/javascript" : "text/plain",
    });
  }
}
files.set("/", { type: "text/html", raw: Buffer.from(`<!doctype html>
<meta charset="utf-8"><title>Tactical WebGPU benchmark</title>
<script>window.swarmStatus = () => ({})</script>
<script type="module">
  import("/bench/tactical_fit.mjs").catch((error) => { window.benchError = error.stack; });
</script>`) });
for (const [i, path] of positionals.entries()) {
  files.set(`/workloads/${i}`, { type: "application/json", raw: await readFile(path) });
}

const { server, origin } = await serve(files);
try {
  await withChrome(values.chrome, async (devtools, browser) => {
    const tab = await devtools.open(origin);
    await waitFor(async () => {
      const status = await devtools.evaluate(tab.sessionId, "window.benchError || Boolean(window.runTacticalFit)");
      if (typeof status === "string") throw new Error(status);
      return status;
    }, "Tactical WebGPU initialization", 30_000);
    const report = { browser: browser.product, node: process.version, cpu: cpus()[0]?.model, cases: [] };
    for (const [i, path] of positionals.entries()) {
      const workload = basename(path);
      const url = `/workloads/${i}`;
      const inputSha256 = createHash("sha256").update(files.get(url).raw).digest("hex");
      console.error(`Running ${workload}`);
      const backends = limited ? (values.backend ? [values.backend] : ["fourWorkers", "webgpu"]) : [undefined];
      for (const backend of backends) {
        const opts = JSON.stringify({ checkOnly: values.check, budgetMs, updates, backend });
        const result = await devtools.evaluate(tab.sessionId, `runTacticalFit(${JSON.stringify(url)}, ${opts})`);
        if (limited) {
          const checkpoint = Buffer.from(result.checkpoint, "base64");
          delete result.checkpoint;
          result.checkpointPath = join(checkpointDir, `${backend}.swc2`);
          result.checkpointSha256 = createHash("sha256").update(checkpoint).digest("hex");
          await writeFile(result.checkpointPath, checkpoint);
        }
        report.cases.push({ workload, inputSha256, ...result });
        console.log(JSON.stringify(report.cases.at(-1), null, 2));
      }
      if (values.output) await writeFile(values.output, JSON.stringify(report, null, 2) + "\n");
    }
  }, { timeoutMs: 25 * 60_000 });
} finally {
  server.close();
}
