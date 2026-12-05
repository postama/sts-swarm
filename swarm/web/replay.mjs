import { modelBundle } from "./blobs.mjs";
import { createWorker } from "./worker_pool.mjs";

class ReplayWorkerExited extends Error {}

export class ReplayWorker {
  #worker;
  #model;
  #configured = false;
  #closed = false;

  async #boot() {
    if (this.#worker) return this.#worker;
    const worker = await createWorker();
    try {
      await worker.vm.boot();
      if (this.#closed) throw new Error("Replay worker closed");
      this.#worker = worker;
      return worker;
    } catch (reason) {
      worker.vm.deinit();
      throw new Error(`Booting replay worker: ${reason}${worker.diagnostics()}`, { cause: reason });
    }
  }

  async #call(args) {
    const worker = await this.#boot();
    try {
      return await worker.vm.call("spire_swarm_worker", args, { timeoutMs: 180_000 });
    } catch (reason) {
      worker.vm.deinit();
      this.#worker = undefined;
      this.#configured = false;
      console.warn("Replay worker failed", reason, worker.diagnostics());
      const Failure = reason.t === "vm:exited" ? ReplayWorkerExited : Error;
      throw new Failure("Replay worker stopped. Try replaying this seed again.", { cause: reason });
    }
  }

  async inspect(base, manifest, result, seed, provider, readExperience) {
    if (this.#closed) throw new Error("Replay worker closed");
    const { chunk_size: count, start_seed, workload } = manifest;
    const { chunk_index: index, digest } = result;
    const start = start_seed + index * count;
    if (!Number.isSafeInteger(seed) || seed < start || seed - start >= count) {
      throw new Error("Choose a seed in this chunk.");
    }

    const args = workload === "tactical_self_play"
      ? await this.#tactical(base, manifest, result, start, seed, provider, readExperience)
      : ["trace", workload, seed, start, count, digest];
    let json;
    try {
      json = await this.#replay(args);
    } catch (reason) {
      if (!(reason instanceof ReplayWorkerExited) || this.#closed) throw reason;
      // Popcorn's heap can be exhausted after several large replays. Reuse the
      // loaded model, but make the next attempt on a fresh VM.
      json = await this.#replay(args);
    }
    const trace = JSON.parse(json);
    if (trace.error) throw new Error(trace.error);
    return trace;
  }

  async #replay(args) {
    if (args[1] === "tactical_self_play" && !this.#configured) {
      await this.#call(["tactical_configure", JSON.stringify(this.#model.schema)]);
      this.#configured = true;
    }
    return this.#call(args);
  }

  async #tactical(base, { id, model_revision: revision, simulations, chunk_size: count },
    { chunk_index: index, digest }, start, seed, provider, readExperience) {
    const bytes = await readExperience(digest);
    const [version, manifestId, modelRevision, chunk, episodes] = JSON.parse(new TextDecoder().decode(bytes));
    if (version !== 1 || manifestId !== id || modelRevision !== revision || chunk !== index ||
        !Array.isArray(episodes) || episodes.length !== count ||
        !episodes.every((episode, offset) => Array.isArray(episode) && episode[0] === start + offset)) {
      throw new Error("The experience blob does not match this experiment and chunk.");
    }

    if (this.#model?.revision !== revision) {
      await this.#model?.runtime.close();
      this.#model = undefined;
      this.#configured = false;
      const { bytes, schema } = await modelBundle(base, revision, location.origin);
      const { createTacticalModel } = await import("./model_runtime.mjs");
      const model = await createTacticalModel(bytes, schema, provider);
      if (this.#closed) {
        await model.close();
        throw new Error("Replay worker closed");
      }
      this.#model = { revision, runtime: model, schema };
      globalThis.spireTacticalPredict = async (packed) => JSON.stringify(await model.predict(packed, true));
    }

    return ["trace", "tactical_self_play", seed, simulations, JSON.stringify(episodes[seed - start])];
  }

  close() {
    this.#closed = true;
    this.#worker?.vm.deinit();
    if (this.#model) {
      delete globalThis.spireTacticalPredict;
      void this.#model.runtime.close().catch(() => {});
      this.#model = undefined;
    }
  }
}
