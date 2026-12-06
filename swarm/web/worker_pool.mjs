const rolloutBudgets = { combat: 256, run: 32 };

export async function createWorker() {
  const { Popcorn, schedulers } = await import("./out/index.mjs");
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
  return { vm, diagnostics: () => output ? `\n${output}` : "" };
}

export class WorkerCallError extends Error {}

export async function engineVersion(workerFactory = createWorker) {
  const { vm, diagnostics } = await workerFactory();
  try {
    await vm.boot();
    return await vm.call("spire_swarm_worker", ["engine_version"], { timeoutMs: 10_000 });
  } catch (error) {
    throw new Error(`Checking Popcorn engine version: ${error}${diagnostics()}`, { cause: error });
  } finally {
    vm.deinit();
  }
}

export class WorkerPool {
  replacementBoots = 0;
  #closed = false;

  constructor(count, workerFactory = createWorker) {
    // Untouched slots are undefined. Retired slots are null.
    this.workers = Array(count).fill(undefined);
    this.workerFactory = workerFactory;
  }

  async #bootSlot(slot, replacement = false) {
    if (this.#closed) throw new Error("Worker pool closed");
    const worker = await this.workerFactory();
    try {
      await worker.vm.boot();
      if (this.#closed) throw new Error("Worker pool closed");
      this.workers[slot] = { ...worker, used: 0 };
      if (replacement) this.replacementBoots++;
    } catch (error) {
      worker.vm.deinit();
      throw new Error(`Booting Popcorn worker: ${error}${worker.diagnostics()}`, { cause: error });
    }
  }

  #retire(slot) {
    const worker = this.workers[slot];
    this.workers[slot] = null;
    worker?.vm.deinit();
  }

  async boot() {
    const start = performance.now();
    return Promise.all(this.workers.map(async (_, slot) => {
      await this.#bootSlot(slot);
      return performance.now() - start;
    }));
  }

  warm(kind) {
    return Promise.all(this.workers.map(async (_, slot) =>
      JSON.parse(await this.#rollouts(slot, kind, 1, 2, 0))));
  }

  async #call(slot, args, timeoutMs = 120_000) {
    if (!this.workers[slot]) await this.#bootSlot(slot, this.workers[slot] === null);
    const { vm, diagnostics } = this.workers[slot];
    try {
      return await vm.call("spire_swarm_worker", args, { timeoutMs });
    } catch (error) {
      const failure = new WorkerCallError(`${args.slice(0, 4).join(", ")}: ${error}${diagnostics()}`, { cause: error });
      this.#retire(slot);
      if (!this.#closed) {
        try {
          await this.#bootSlot(slot, true);
        } catch (bootError) {
          throw new WorkerCallError(`${failure.message}; ${bootError.message}`, { cause: bootError });
        }
      }
      throw failure;
    }
  }

  async #rollouts(slot, kind, start, count, ascension, partial = false) {
    const cost = count / rolloutBudgets[kind];
    if (this.workers[slot]?.used + cost > 1) this.#retire(slot);
    const args = partial ? ["rollout_outcomes", kind, start, count, ascension] : [kind, start, count, ascension];
    const result = await this.#call(slot, args);
    if (this.workers[slot]) this.workers[slot].used += cost;
    return result;
  }

  async run(slot, kind, start, count, ascension = 0) {
    const budget = rolloutBudgets[kind];
    if (count <= budget) return JSON.parse(await this.#rollouts(slot, kind, start, count, ascension));

    // Older manifests can specify larger chunks. Preserve their original digest.
    const parts = [];
    for (let offset = 0; offset < count; offset += budget) {
      parts.push(await this.#rollouts(slot, kind, start + offset, Math.min(budget, count - offset), ascension, true));
    }
    return JSON.parse(await this.#call(slot, ["rollout_summary", kind, JSON.stringify(parts)]));
  }

  close() {
    if (this.#closed) return;
    this.#closed = true;
    this.workers.forEach((_, slot) => this.#retire(slot));
  }
}
