import { Popcorn, schedulers } from "./out/index.mjs";

const form = document.querySelector("form");
const button = form.querySelector("button");
const status = document.querySelector("#status");
const results = document.querySelector("#results");
const workerCounts = [1, 2, 4];
const chunksPerVm = 4;
const round = (value) => value.toFixed(2);

async function loadJson(path) {
  const response = await fetch(path);
  if (!response.ok) throw new Error(`${path} returned HTTP ${response.status}`);
  return response.json();
}

async function runChunk({ vm, diagnostics }, kind, start, count) {
  try {
    const json = await vm.call("spire_swarm_worker", [kind, start, count], { timeoutMs: 120_000 });
    return JSON.parse(json);
  } catch (error) {
    throw new Error(`${kind}, seed ${start}, count ${count}: ${error}${diagnostics()}`);
  }
}

function createWorker() {
  let output = "";
  const record = (chunk) => { output = (output + chunk).slice(-2048); };
  const vm = new Popcorn({
    beam: {
      // Popcorn itself creates a dedicated Web Worker for each VM.
      emulatorArgs: schedulers({ base: 1, dirtyCpu: 1, dirtyIo: 1 }),
    },
    timeoutsMs: { boot: 60_000, appStartup: 60_000 },
    onStdout: record,
    onStderr: record,
    onError: (event) => record(`\n${event.kind}: ${event.data}`),
  });
  return { vm, chunks: 0, diagnostics: () => output ? `\n${output}` : "" };
}

async function bootWorker({ vm, diagnostics }) {
  try {
    await vm.boot();
  } catch (error) {
    throw new Error(`Booting Popcorn worker: ${error}${diagnostics()}`);
  }
}

async function measure(workloads, count) {
  status.textContent = `Booting ${count} Popcorn worker(s)…`;
  const bootStart = performance.now();
  const workers = Array.from({ length: count }, createWorker);

  try {
    const workerBootMs = await Promise.all(workers.map(async (worker) => {
      await bootWorker(worker);
      return performance.now() - bootStart;
    }));
    const bootMs = Math.max(...workerBootMs);
    const rows = [];

    for (const [kind, { chunks, native }] of Object.entries(workloads)) {
      status.textContent = `Running ${kind} with ${count} worker(s)…`;
      await Promise.all(workers.map((worker) => runChunk(worker, kind, 1, 2)));

      const outcomes = new Array(chunks.length);
      let next = 0;
      let replacementBoots = 0;
      const start = performance.now();
      await Promise.all(workers.map(async (worker, slot) => {
        while (next < chunks.length) {
          const index = next++;
          const chunk = chunks[index];
          if (worker.chunks === chunksPerVm) {
            // Sustained campaigns exhausted the Wasm BEAM allocator.
            worker.vm.deinit();
            worker = workers[slot] = createWorker();
            await bootWorker(worker);
            replacementBoots++;
          }
          outcomes[index] = await runChunk(worker, kind, chunk.start, chunk.count);
          worker.chunks++;
        }
      }));
      const seconds = (performance.now() - start) / 1000;

      for (const [index, { start, result }] of chunks.entries()) {
        const actual = outcomes[index];
        if (Object.keys(actual).length !== Object.keys(result).length ||
            !Object.entries(result).every(([key, value]) => actual[key] === value)) {
          throw new Error(`${kind}, ${count} worker(s), seed ${start}: parity failed. ` +
            `Native ${JSON.stringify(result)}, browser ${JSON.stringify(actual)}`);
        }
      }

      const simulations = chunks.reduce((total, chunk) => total + chunk.count, 0);
      rows.push({
        kind, workers: count, seconds, simulations, bootMs, workerBootMs, replacementBoots,
        simsPerSec: simulations / seconds,
        native: native.find((row) => row.workers === count),
        matchedChunks: chunks.length,
      });
    }
    return rows;
  } finally {
    workers.forEach(({ vm }) => vm.deinit());
  }
}

function show(row) {
  const tr = results.insertRow();
  for (const value of [
    row.kind, row.workers, `${Math.round(row.bootMs)} ms`, round(row.simsPerSec),
    row.scaling == null ? "—" : `${round(row.scaling)}×`,
    round(row.native.sims_per_sec), `${round(row.native.scaling)}×`,
    `${row.matchedChunks}/${row.matchedChunks}`,
  ]) {
    tr.insertCell().textContent = value;
  }
}

async function run(counts) {
  if (!crossOriginIsolated) throw new Error("Cross-origin isolation is required.");
  const [workloads, bundle] = await Promise.all([loadJson("./native.json"), loadJson("./bundle.json")]);
  const mib = (bytes) => `${round(bytes / 2 ** 20)} MiB`;
  document.querySelector("#bundle").textContent =
    `Cooked bundle: ${mib(bundle.rawBytes)} raw, ${mib(bundle.gzipBytes)} gzip.`;
  const visibility = new Set([document.visibilityState]);
  const recordVisibility = () => visibility.add(document.visibilityState);
  document.addEventListener("visibilitychange", recordVisibility);
  const rows = [];
  try {
    for (const count of counts) {
      for (const row of await measure(workloads, count)) {
        const baseline = rows.find((first) => first.kind === row.kind && first.workers === 1);
        row.scaling = count === 1 ? 1 : baseline ? row.simsPerSec / baseline.simsPerSec : null;
        rows.push(row);
        show(row);
      }
    }
  } finally {
    document.removeEventListener("visibilitychange", recordVisibility);
  }
  return { rows, bundle, userAgent: navigator.userAgent, visibility: [...visibility] };
}

async function execute(counts, report = false) {
  button.disabled = true;
  results.replaceChildren();
  let outcome;
  try {
    outcome = await run(counts);
    status.textContent = "Every browser chunk matched the native result.";
  } catch (error) {
    outcome = { error: String(error) };
    status.textContent = outcome.error;
  } finally {
    button.disabled = false;
  }
  if (report) {
    await fetch("./report", {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify(outcome),
    });
  }
}

form.addEventListener("submit", (event) => {
  event.preventDefault();
  const selection = document.querySelector("#workers").value;
  void execute(selection === "all" ? workerCounts : [Number(selection)]);
});

if (new URLSearchParams(location.search).get("autorun") === "1") {
  void execute(workerCounts, true);
}
