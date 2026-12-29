import { mkdir, readFile, writeFile } from "node:fs/promises";
import { createHash } from "node:crypto";
import { cpus } from "node:os";
import { basename, join } from "node:path";
import { parseArgs } from "node:util";
import { withTacticalBrowser } from "./bench/tactical_browser.mjs";

const { positionals, values } = parseArgs({ allowPositionals: true, options: {
  chrome: { type: "string" },
  output: { type: "string" },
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
if (checkpointDir && positionals.length !== 1) {
  throw new Error("--checkpoint-dir requires exactly one workload");
}
if (limited && ((budgetMs !== undefined && updates !== undefined) ||
    !Number.isSafeInteger(limit) || limit < 1 || !checkpointDir)) {
  throw new Error("Use one positive --budget-ms or --updates with --checkpoint-dir and one workload");
}
if (values.backend && (!limited || !["fourWorkers", "webgpu"].includes(values.backend))) {
  throw new Error("--backend selects fourWorkers or webgpu for a limited fit");
}
if (checkpointDir) await mkdir(checkpointDir, { recursive: true });

await withTacticalBrowser(values.chrome, async ({ files, fit, browser }) => {
  for (const [i, path] of positionals.entries()) {
    files.set(`/workloads/${i}`, { type: "application/json", raw: await readFile(path) });
  }

  const report = { browser: browser.product, node: process.version, cpu: cpus()[0]?.model, cases: [] };
  for (const [i, path] of positionals.entries()) {
    const workload = basename(path);
    const url = `/workloads/${i}`;
    const inputSha256 = createHash("sha256").update(files.get(url).raw).digest("hex");
    console.error(`Running ${workload}`);
    if (limited) {
      const backends = values.backend ? [values.backend] : ["fourWorkers", "webgpu"];
      for (const backend of backends) {
        const result = await fit(url, { budgetMs, updates, backend });
        const checkpoint = Buffer.from(result.checkpoint, "base64");
        delete result.checkpoint;
        result.checkpointPath = join(checkpointDir, `${backend}.swc2`);
        result.checkpointSha256 = createHash("sha256").update(checkpoint).digest("hex");
        await writeFile(result.checkpointPath, checkpoint);
        report.cases.push({ workload, inputSha256, ...result });
        console.log(JSON.stringify(report.cases.at(-1), null, 2));
      }
    } else {
      const result = await fit(url, {});
      if (checkpointDir) {
        for (const [backend, pair] of Object.entries(result.backends)) {
          const checkpoint = Buffer.from(pair.completeFit.checkpoint, "base64");
          pair.completeFit.checkpointPath = join(checkpointDir, `${backend}.swc2`);
          pair.updateOnly.checkpointPath = pair.completeFit.checkpointPath;
          const transferredSha256 = createHash("sha256").update(checkpoint).digest("hex");
          if (transferredSha256 !== pair.completeFit.checkpointSha256) {
            throw new Error(`${backend} checkpoint digest changed during transfer`);
          }
          await writeFile(pair.completeFit.checkpointPath, checkpoint);
          delete pair.completeFit.checkpoint;
          delete pair.updateOnly.checkpoint;
        }
      } else {
        for (const pair of Object.values(result.backends)) {
          delete pair.completeFit.checkpoint;
          delete pair.updateOnly.checkpoint;
        }
      }
      report.cases.push({ workload, inputSha256, ...result });
      console.log(JSON.stringify(report.cases.at(-1), null, 2));
    }
    if (values.output) await writeFile(values.output, JSON.stringify(report, null, 2) + "\n");
  }
});
