import { WorkerPool } from "./worker_pool.mjs";

const form = document.querySelector("form");
const button = form.querySelector("button");
const status = document.querySelector("#status");
const results = document.querySelector("#results");
const workerCounts = [1, 2, 4];
const round = (value) => value.toFixed(2);

async function loadJson(path) {
  const response = await fetch(path);
  if (!response.ok) throw new Error(`${path} returned HTTP ${response.status}`);
  return response.json();
}

async function measure(workloads, count) {
  status.textContent = `Booting ${count} Popcorn worker(s)…`;
  const pool = new WorkerPool(count);

  try {
    const workerBootMs = await pool.boot();
    const bootMs = Math.max(...workerBootMs);
    const rows = [];

    for (const [kind, { chunks, native }] of Object.entries(workloads)) {
      status.textContent = `Running ${kind} with ${count} worker(s)…`;
      await pool.warm(kind);

      const outcomes = new Array(chunks.length);
      let next = 0;
      const initialReplacements = pool.replacementBoots;
      const start = performance.now();
      await Promise.all(pool.workers.map(async (_worker, slot) => {
        while (next < chunks.length) {
          const index = next++;
          const chunk = chunks[index];
          outcomes[index] = await pool.run(slot, kind, chunk.start, chunk.count);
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
        kind, workers: count, seconds, simulations, bootMs, workerBootMs,
        replacementBoots: pool.replacementBoots - initialReplacements,
        simsPerSec: simulations / seconds,
        native: native.find((row) => row.workers === count),
        matchedChunks: chunks.length,
      });
    }
    return rows;
  } finally {
    pool.close();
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
