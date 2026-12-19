import assert from "node:assert/strict";
import { execFileSync } from "node:child_process";
import { writeFile } from "node:fs/promises";
import { arch, cpus, platform, totalmem } from "node:os";
import { setTimeout as delay } from "node:timers/promises";
import { parseArgs } from "node:util";
import { attachRelay } from "../signaling/local.mjs";
import { launchCampaign, openAdmin, reports, waitFor, withChrome } from "./chrome.mjs";
import { loadSwarmAssets, serve } from "./hosting.mjs";

const { values } = parseArgs({ options: {
  "skip-build": { type: "boolean" }, chrome: { type: "string" }, output: { type: "string" },
  duration: { type: "string", default: "60" }, warmup: { type: "string", default: "60" },
  repetitions: { type: "string", default: "2" }, slots: { type: "string", default: "1,2" },
  views: { type: "string", default: "background,experiments,swarm,diagnostics" },
  "local-slots": { type: "string", default: "0" }, simulations: { type: "string", default: "1" },
} });
const duration = Number(values.duration);
const warmup = Number(values.warmup);
const repetitions = Number(values.repetitions);
const localSlots = Number(values["local-slots"]);
const simulations = Number(values.simulations);
const slots = values.slots ? values.slots.split(",").map(Number) : [];
const views = values.views.split(",");
assert(duration > 0 && warmup >= 0 && duration + warmup < 300);
assert(Number.isInteger(repetitions) && repetitions > 0);
assert(Number.isInteger(localSlots) && localSlots >= 0);
assert(Number.isInteger(simulations) && simulations > 0);
assert(slots.every((n) => Number.isInteger(n) && n > 0));
assert(views.every((view) => ["background", "experiments", "swarm", "diagnostics", "connected", "idle"].includes(view)));
assert(values.output, "Supply --output with a path for the JSON report");

const report = {
  commit: execFileSync("git", ["rev-parse", "HEAD"], { encoding: "utf8" }).trim(),
  dirty: Boolean(execFileSync("git", ["status", "--porcelain"], { encoding: "utf8" }).trim()),
  host: { platform: platform(), arch: arch(), cpu: cpus()[0]?.model, logicalCpus: cpus().length, memoryBytes: totalmem() },
  scope: "Same host, isolated Chrome contexts. Admin page CDP metrics only. Background throttling disabled by the test harness. Throughput is newly observed accepted self-play results, including synchronization lag.",
  workload: {
    mode: "campaign_self_play", character: "all", ascension: 0,
    runs: 1024, rounds: 1, simulations, evalRuns: 0, width: 8, layers: 1, heads: 1, seed: 101,
  },
  duration, warmup, repetitions, slots, localSlots, trials: [],
};
const service = await serve(await loadSwarmAssets(values["skip-build"]), { attach: attachRelay });
try {
  for (let repetition = 0; repetition < repetitions; repetition++) {
    // Reverse alternate passes to reduce systematic ordering effects.
    for (const view of repetition % 2 ? [...views].reverse() : views) {
      const trial = await withChrome(values.chrome, async (devtools, browser) => {
        const { tab, workerUrl } = await openAdmin(devtools, service.origin, "monitoring");
        const evaluate = (code) => devtools.evaluate(tab.sessionId, code);
        const state = async () => (await reports(devtools, [tab]))[0];
        const active = view !== "idle" && view !== "connected";
        const contributors = [];
        const expectedSlots = active ? slots.reduce((sum, n) => sum + n, localSlots) : 0;
        if (view === "connected") {
          const { browserContextId } = await devtools.call("Target.createBrowserContext");
          const { publicKey } = await state();
          await devtools.open(`${service.origin}/?room=monitoring&admin=${publicKey}`, undefined, { browserContextId });
          await waitFor(async () => (await state()).connected === 1, "compute-free observer");
        }
        if (active) {
          for (const count of slots) {
            const { browserContextId } = await devtools.call("Target.createBrowserContext");
            const url = new URL(workerUrl);
            url.searchParams.set("workers", count);
            contributors.push(await devtools.open(url.href, undefined, { browserContextId }));
          }
          if (localSlots) {
            await evaluate(`document.querySelector("#show-swarm").click()`);
            await waitFor(() => evaluate(`!!document.querySelector("#start-contributing:enabled")`), "contribution controls");
            await evaluate(`{
              const input = document.querySelector("#worker-count");
              input.value = "${localSlots}";
              input.dispatchEvent(new Event("change", { bubbles: true }));
              document.querySelector("#start-contributing").click();
            }`);
            await evaluate(`document.querySelector("#show-experiments").click()`);
          }
          if (expectedSlots) await waitFor(async () => (await state()).activeWorkers === expectedSlots, "advertised slots");
          await launchCampaign(devtools, tab, report.workload.runs, { simulations });
          const manifest = await waitFor(async () => (await state()).manifest, "campaign launch");
          const { workload: mode, character, ascension, chunk_count, start_seed, rounds, simulations: search,
            eval_runs, width, heads, layers } = manifest;
          assert.deepEqual({
            mode, character, ascension, runs: chunk_count, seed: start_seed, rounds,
            simulations: search, evalRuns: eval_runs, width, heads, layers,
          }, report.workload);
          if (expectedSlots) await waitFor(async () => (await state()).results.length > 0, "campaign results");
        }
        if (view === "swarm" || view === "diagnostics") {
          await evaluate('document.querySelector("#show-swarm").click()');
          await waitFor(() => evaluate('!!document.querySelector("#swarm-diagnostics summary")'), "Swarm workspace");
          if (view === "diagnostics") await evaluate('document.querySelector("#swarm-diagnostics summary").click()');
        }
        if (view === "background") await devtools.open(service.origin + "/control.html?manual=1");
        else await devtools.call("Page.bringToFront", {}, tab.sessionId);
        await devtools.call("Performance.enable", {}, tab.sessionId);
        await delay(warmup * 1000);
        async function sample() {
          const current = await state();
          const { metrics } = await devtools.call("Performance.getMetrics", {}, tab.sessionId);
          const peers = await Promise.all(contributors.map(({ sessionId }) =>
            devtools.evaluate(sessionId, `(async () => {
              const { peerId, workers, activeWorkers, connected, joined, otpReady, error, controlFailure, done, connections } = await swarmStatus();
              return { peerId, workers, activeWorkers, connected, joined, otpReady, error, controlFailure, done,
                connections: connections.map(({ channel, rtc, ice }) => ({ channel, rtc, ice })),
                hidden: document.hidden };
            })()`)));
          return {
            metrics: Object.fromEntries(metrics.map(({ name, value }) => [name, value])),
            completed: current.results.reduce((sum, { summary }) => sum + summary.count, 0),
            contributors: peers.map(({ peerId, ...peer }, index) => ({
              ...peer, requestedSlots: slots[index], acceptedRuns: current.byPeer[peerId] ?? 0,
            })),
            localAcceptedRuns: current.byPeer[current.peerId] ?? 0,
            workers: current.activeWorkers, done: current.done, connected: current.connected,
            hidden: await evaluate("document.hidden"), engineVersion: current.engineVersion,
          };
        }
        const before = await sample();
        await delay(duration * 1000);
        const after = await sample();
        const seconds = after.metrics.Timestamp - before.metrics.Timestamp;
        const timingMs = Object.fromEntries(["TaskDuration", "ScriptDuration", "LayoutDuration", "RecalcStyleDuration"]
          .map((name) => [name, after.metrics[name] === undefined ? null : 1000 * (after.metrics[name] - before.metrics[name])]));
        const completed = after.completed - before.completed;
        return { view, repetition: repetition + 1, browser: browser.product, seconds, timingMs, completed,
          runsPerMinute: completed * 60 / seconds, before, after, expectedSlots,
          comparableAtEndpoints: active && expectedSlots > 0 && !before.done && !after.done &&
            before.workers === expectedSlots && after.workers === expectedSlots &&
            [before, after].every(({ contributors }) => contributors.every(({ error }) => !error)) };
      });
      report.trials.push(trial);
      await writeFile(values.output, JSON.stringify(report, null, 2) + "\n");
      console.log(`${trial.view} #${trial.repetition}: ${trial.timingMs.TaskDuration.toFixed(1)} ms renderer tasks, ${trial.completed} runs, ${trial.runsPerMinute.toFixed(1)} runs/min, ${trial.seconds.toFixed(2)} s, hidden=${trial.after.hidden}, slots=${trial.before.workers}→${trial.after.workers}/${trial.expectedSlots}`);
    }
  }
} finally {
  for (const socket of service.relay.clients) socket.terminate();
  service.relay.close();
  service.server.closeAllConnections();
  service.server.close();
}
