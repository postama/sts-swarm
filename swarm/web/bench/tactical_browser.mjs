import { readFile, readdir } from "node:fs/promises";
import { waitFor, withChrome } from "../chrome.mjs";
import { serve } from "../hosting.mjs";

export async function withTacticalBrowser(chrome, run) {
  const web = new URL("../", import.meta.url);
  const files = new Map();
  for (const directory of ["./", "bench/"]) {
    for (const file of await readdir(new URL(directory, web))) {
      if (!file.endsWith(".mjs") && !file.endsWith(".wgsl") && !file.endsWith(".json")) continue;
      const path = new URL(directory + file, web);
      files.set(path.pathname.slice(web.pathname.length - 1), {
        raw: await readFile(path),
        type: file.endsWith(".mjs") ? "text/javascript" : file.endsWith(".json") ? "application/json" : "text/plain",
      });
    }
  }
  files.set("/", { type: "text/html", raw: Buffer.from(`<!doctype html>
  <meta charset="utf-8"><title>Tactical WebGPU benchmark</title>
  <script>window.swarmStatus = () => ({})</script>
  <script type="module">
    import("/bench/tactical_fit.mjs").catch((error) => { window.benchError = error.stack; });
  </script>`) });

  const { server, origin } = await serve(files);
  try {
    return await withChrome(chrome, async (devtools, browser) => {
      const tab = await devtools.open(origin);
      await waitFor(async () => {
        const status = await devtools.evaluate(tab.sessionId, "window.benchError || Boolean(window.runTacticalFit)");
        if (typeof status === "string") throw new Error(status);
        return status;
      }, "Tactical WebGPU initialization", 30_000);
      const fit = async (path, options) => {
        const call = `runTacticalFit(${JSON.stringify(path)}, ${JSON.stringify(options)})`;
        return devtools.evaluate(tab.sessionId, call);
      };
      return run({ files, fit, browser });
    }, { timeoutMs: 25 * 60_000 });
  } finally {
    server.close();
  }
}
