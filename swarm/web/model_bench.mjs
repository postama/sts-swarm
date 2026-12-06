import { readFile, writeFile } from "node:fs/promises";
import { join } from "node:path";
import { parseArgs } from "node:util";
import { withChrome } from "./chrome.mjs";
import { loadAssets, mix, serve, tacticalAssets } from "./hosting.mjs";

const { values: options } = parseArgs({ options: {
  headless: { type: "boolean" }, chrome: { type: "string" },
  "skip-build": { type: "boolean" }, "skip-campaign": { type: "boolean" }, out: { type: "string" },
} });
if (!options.headless) throw new Error("Run with --headless");
if (!options["skip-build"]) mix("popcorn.cook", "--out-dir", "web/out");

async function browserBenchmark(skipCampaign) {
  const { createWorker } = await import("/worker_pool.mjs");
  const { readWeights } = await import("/tactical_trainer.mjs");
  const { createBrowserPredictor, encodeBrowserModel } = await import("/browser_model.mjs");
  const { configureCampaignPredictor, freshCampaignModel } = await import("/campaign_model.mjs");
  const { runCampaign } = await import("/campaign_rollout.mjs");
  const [{ frames, batch }, weights, tacticalSchema] = await Promise.all([
    fetch("/parity_fixtures.json").then((r) => r.json()),
    fetch("/weights.bin").then((r) => r.arrayBuffer()),
    fetch("/schema.json").then((r) => r.json()),
  ]);

  const tactical = encodeBrowserModel(readWeights(weights, tacticalSchema), undefined, tacticalSchema);
  globalThis.spireTacticalPredict = createBrowserPredictor(tactical, tacticalSchema);

  async function onWorker(work) {
    const { vm, diagnostics } = await createWorker();
    try {
      await vm.boot();
      await vm.call("spire_swarm_worker", ["tactical_configure", JSON.stringify(tacticalSchema)]);
      const call = async (...args) =>
        JSON.parse(await vm.call("spire_swarm_worker", args, { timeoutMs: 180_000 }));
      return await work(call);
    } catch (error) {
      throw new Error(error + diagnostics());
    } finally {
      vm.deinit();
    }
  }

  const bridge = await onWorker((call) =>
    call("tensor_bridge_probe", JSON.stringify([frames[0].combat])));
  const bridgedParity = await onWorker(async (call) => {
    const comparisons = [];
    for (const reference of frames) {
      comparisons.push([await call("tactical_frames", JSON.stringify([reference.combat])), reference]);
    }
    comparisons.push([await call("tactical_frames", JSON.stringify(frames.map((frame) => frame.combat))), batch]);
    let error = 0;
    for (const [predictions, expected] of comparisons) {
      if (predictions.length !== expected.policy.length) throw new Error("Unexpected prediction count");
      for (const [i, row] of predictions.entries()) {
        for (const key of ["policy", "value"]) {
          if (row[key].length !== expected[key][i].length) throw new Error("Unexpected prediction shape");
          for (const [j, value] of row[key].entries()) error = Math.max(error, Math.abs(value - expected[key][i][j]));
        }
      }
    }
    if (!(error < 1e-4)) throw new Error("Bridged EXLA parity failed: " + error);
    return error;
  });

  const combat = [];
  for (const { character, initial_combat, deck, search_seed } of frames) {
    const spec = JSON.stringify({ initial_combat, deck, search_seed });
    const row = await onWorker((call) => call("tactical_run", spec, 8, 120));
    combat.push({ character, ...row });
  }
  const times = Object.fromEntries(
    ["encoding_ms", "callback_ms", "rules_ms", "observe_ms", "consequence_preview_ms", "pass_loss_ms",
      "step_ms", "inference_ms", "js_encoding_ms", "wall_ms", "inference_calls"]
      .map((key) => [key, combat.reduce((sum, row) => sum + (row.timings[key] ?? 0), 0)]));
  times.bridge_ms = times.callback_ms - times.inference_ms - times.js_encoding_ms;
  times.packing_and_bridge_ms = times.encoding_ms + times.bridge_ms;

  const campaign = [];
  const revision = freshCampaignModel(101);
  if (!skipCampaign) {
    configureCampaignPredictor(revision);
    for (const seed of [101, 102, 103, 104]) {
      const started = performance.now();
      const { episode, summary } = await runCampaign(seed, 4);
      const elapsed_ms = performance.now() - started;
      const bytes = Uint8Array.fromBase64(episode);
      const raw = await new Response(new Blob([bytes]).stream()
        .pipeThrough(new DecompressionStream("gzip"))).arrayBuffer();
      const experience_sha256 = new Uint8Array(await crypto.subtle.digest("SHA-256", raw)).toHex();
      const { trace } = await runCampaign(seed, 4, { digest: experience_sha256 });
      if (trace.verification !== "experience_record") throw new Error("Unverified campaign replay");
      const [, recordedSummary, strategic, combats] = JSON.parse(new TextDecoder().decode(raw));
      const strategicActions = recordedSummary.truncated ? strategic : strategic.map((row) => row[1]);
      const combatActions = combats.map((combat) => combat.selected ?? combat.frames.map((row) => row[2]));
      const playback = await onWorker((call) => call("playback", "campaign_self_play", seed,
        JSON.stringify([strategicActions, combatActions, recordedSummary]), 0, "all"));
      const { verification: playbackVerification, ...played } = playback;
      const { verification, ...audited } = trace;
      if (playbackVerification !== "recorded_actions") throw new Error("Unverified campaign playback: " + playback.error);
      const ordered = (value) => JSON.stringify(value, (_, entry) =>
        entry && typeof entry === "object" && !Array.isArray(entry)
          ? Object.fromEntries(Object.entries(entry).sort(([a], [b]) => a.localeCompare(b)))
          : entry);
      if (ordered(played) !== ordered(audited)) {
        const fields = Object.keys(played).filter((key) => ordered(played[key]) !== ordered(audited[key]));
        throw new Error("Campaign playback disagrees with model audit for seed " + seed + ": " + fields.join(", "));
      }
      campaign.push({ seed, elapsed_ms, gzip_bytes: bytes.length, raw_bytes: raw.byteLength,
        experience_sha256, verification, playback: playbackVerification, summary });
    }
  }
  return { bridge, bridgedParity, combat, times, campaign,
    stw2_bytes: tactical.byteLength, swc2_bytes: revision.byteLength };
}

const files = await loadAssets([...tacticalAssets, "worker_pool.mjs", "protocol.mjs"], "tactical_schema.mjs");
const fixture = join(import.meta.dirname, "../test/fixtures/tactical_exla");
for (const [name, type] of [["weights.bin", "application/octet-stream"], ["parity_fixtures.json", "application/json"], ["schema.json", "application/json"]]) {
  files.set("/" + name, { raw: await readFile(join(fixture, name)), type });
}
const html = `<!doctype html><meta charset="utf-8"><script type="module">
window.swarmStatus = () => true;
window.modelBenchmark = (${browserBenchmark})(${Boolean(options["skip-campaign"])})
  .then((result) => ({ result }), (error) => ({ error: error.stack ?? String(error) }));
</script>`;
files.set("/", { raw: Buffer.from(html), type: "text/html" });
const { server, origin } = await serve(files);
try {
  const report = await withChrome(options.chrome, async (devtools, browser) => {
    const tab = await devtools.open(origin);
    const { result, error } = await devtools.evaluate(tab.sessionId, "window.modelBenchmark");
    if (error) throw new Error(error);
    return { browser: browser.product, ...result };
  });
  await writeFile(options.out ?? join(import.meta.dirname, "board-once-report.json"), JSON.stringify(report, null, 2) + "\n");
  console.table(report.times);
  console.table(report.bridge);
  console.table(report.campaign.map(({ summary, ...row }) => row));
  console.log({ browser: report.browser, bridgedParity: report.bridgedParity,
    stw2_bytes: report.stw2_bytes, swc2_bytes: report.swc2_bytes });
} finally {
  server.closeAllConnections();
  server.close();
}
