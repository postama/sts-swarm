import { writeFile } from "node:fs/promises";
import { parseArgs } from "node:util";
import { attachRelay } from "../signaling/local.mjs";
import { launchCampaign, openAdmin, reports, waitFor, withChrome } from "./chrome.mjs";
import { loadSwarmAssets, serve } from "./hosting.mjs";

const { values } = parseArgs({ options: {
  "skip-build": { type: "boolean" },
  chrome: { type: "string" },
  output: { type: "string" },
} });

const service = await serve(await loadSwarmAssets(values["skip-build"]), { attach: attachRelay });
try {
  const result = await withChrome(values.chrome, async (devtools, browser) => {
    const { tab: admin, workerUrl } = await openAdmin(devtools, service.origin, "round-baseline");
    const { browserContextId } = await devtools.call("Target.createBrowserContext");
    const url = new URL(workerUrl);
    const slots = 4;
    url.searchParams.set("workers", String(slots));
    const contributor = await devtools.open(url.href, undefined, { browserContextId });
    await waitFor(async () => (await reports(devtools, [admin]))[0].activeWorkers === slots, "four contributor slots");
    const runs = 16;
    await launchCampaign(devtools, admin, runs, { rounds: 2, simulations: 4, width: 16, heads: 2 });

    const timeline = [];
    let firstRound;
    let nextRound;
    const start = performance.now();
    await waitFor(async () => {
      const [state, worker] = await reports(devtools, [admin, contributor]);
      firstRound = state.experiments.find(({ manifest }) => manifest.round === 1);
      nextRound = state.experiments.find(({ manifest }) => manifest.round === 2);
      if (firstRound?.trainingError) throw new Error(firstRound.trainingError);
      timeline.push({
        ms: performance.now() - start,
        accepted: firstRound?.results.length ?? 0,
        trainingStatus: state.trainingStatus,
        reportPublished: Boolean(firstRound?.training),
        nextRoundPublished: Boolean(nextRound),
        nextRoundLeases: nextRound?.leaseCount ?? 0,
        readySlots: worker.slots?.filter(({ status }) => status === "Ready").length ?? 0,
      });
      return nextRound?.leaseCount > 0 || nextRound?.results.length > 0;
    }, "next round resumes self-play", 180_000);

    const barrierStart = timeline.findIndex(({ accepted }) => accepted === runs);
    const samples = timeline.slice(barrierStart);
    const lastAccepted = samples[0].ms;
    const idleSlotMs = samples.slice(1).reduce((total, sample, index) =>
      total + (sample.ms - samples[index].ms) * samples[index].readySlots, 0);
    return {
      browser: browser.product,
      lastResultToReportMs: samples.find(({ reportPublished }) => reportPublished).ms - lastAccepted,
      lastResultToNextManifestMs: samples.find(({ nextRoundPublished }) => nextRoundPublished).ms - lastAccepted,
      lastResultToNextLeaseMs: samples.at(-1).ms - lastAccepted,
      idleSlotMs,
      firstRound,
      nextRound: nextRound.manifest,
      timeline,
    };
  });
  if (values.output) await writeFile(values.output, JSON.stringify(result, null, 2));
  const { firstRound, nextRound, timeline, ...summary } = result;
  console.log(JSON.stringify(summary, null, 2));
} finally {
  service.relay?.close?.();
  service.server.close();
}
