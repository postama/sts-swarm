import { Popcorn, schedulers } from "./out/index.mjs";

const chunksPerVm = 4;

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

export class WorkerPool {
  replacementBoots = 0;
  #closed = false;

  constructor(count) {
    this.workers = Array.from({ length: count }, createWorker);
  }

  async boot() {
    const start = performance.now();
    return Promise.all(this.workers.map(async (worker) => {
      await bootWorker(worker);
      return performance.now() - start;
    }));
  }

  async engineVersion() {
    const versions = await Promise.all(this.workers.map(({ vm }) =>
      vm.call("spire_swarm_worker", ["engine_version"], { timeoutMs: 10_000 })));
    if (new Set(versions).size !== 1) throw new Error("Worker engine versions differ");
    return versions[0];
  }

  warm(kind) {
    return Promise.all(this.workers.map((worker) => runChunk(worker, kind, 1, 2)));
  }

  async run(slot, kind, start, count) {
    let worker = this.workers[slot];
    if (worker.chunks === chunksPerVm) {
      // Short-lived BEAM tasks alone did not prevent sustained WASM heap exhaustion.
      worker.vm.deinit();
      worker = this.workers[slot] = createWorker();
      await bootWorker(worker);
      this.replacementBoots++;
    }
    const result = await runChunk(worker, kind, start, count);
    worker.chunks++;
    return result;
  }

  close() {
    if (this.#closed) return;
    this.#closed = true;
    this.workers.forEach(({ vm }) => vm.deinit());
  }
}
