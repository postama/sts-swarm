import { readFile, readdir, writeFile } from "node:fs/promises";
import { createHash } from "node:crypto";
import { cpus } from "node:os";
import { basename } from "node:path";
import { parseArgs } from "node:util";
import { waitFor, withChrome } from "./chrome.mjs";
import { serve } from "./hosting.mjs";

const { positionals, values } = parseArgs({ allowPositionals: true, options: {
  chrome: { type: "string" },
  output: { type: "string" },
  check: { type: "boolean", default: false },
} });
if (!positionals.length) throw new Error("Provide one or more saved training workload JSON files");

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
      const opts = JSON.stringify({ checkOnly: values.check });
      const url = `/workloads/${i}`;
      const inputSha256 = createHash("sha256").update(files.get(url).raw).digest("hex");
      console.error(`Running ${workload}`);
      const result = await devtools.evaluate(tab.sessionId, `runTacticalFit(${JSON.stringify(url)}, ${opts})`);
      report.cases.push({ workload, inputSha256, ...result });
      if (values.output) await writeFile(values.output, JSON.stringify(report, null, 2) + "\n");
      console.log(JSON.stringify(report.cases.at(-1), null, 2));
    }
  }, { timeoutMs: 25 * 60_000 });
} finally {
  server.close();
}
