import { sha256 } from "./blobs.mjs";
import { readCampaignExperience } from "./campaign_experience.mjs";
import { runCampaign } from "./campaign_rollout.mjs";
import { configureCampaignPredictor } from "./campaign_model.mjs";
import { createBrowserPredictor } from "./browser_model.mjs";
import { tacticalSchema } from "./tactical_schema.mjs";
import { createWorker } from "./worker_pool.mjs";

class ReplayWorkerExited extends Error {}

export class ReplayWorker {
  #worker;
  #modelRevision;
  #configured = false;
  #abort = new AbortController();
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

  async inspect(manifest, result, seed, readExperience, modelBytes) {
    if (this.#closed) throw new Error("Replay worker closed");
    const { chunk_size: count, start_seed, workload } = manifest;
    const { chunk_index: index, digest } = result;
    const start = start_seed + index * count;
    if (!Number.isSafeInteger(seed) || seed < start || seed - start >= count) {
      throw new Error("Choose a seed in this chunk.");
    }

    let args = ["trace", workload, seed, start, count, digest];
    if (workload === "tactical_self_play") {
      args = await this.#tactical(manifest, result, start, seed, readExperience, modelBytes);
    } else if (workload === "campaign_self_play") {
      const episode = await readCampaignExperience(await readExperience(digest), manifest, result);
      const expected = await sha256(new TextEncoder().encode(episode.raw));
      if (this.#closed) throw new Error("Replay worker closed");
      if (this.#modelRevision !== manifest.model_revision) {
        configureCampaignPredictor(modelBytes);
        this.#modelRevision = manifest.model_revision;
      }
      const { trace } = await runCampaign(seed, manifest.simulations, expected, this.#abort.signal);
      if (trace.error) throw new Error(trace.error);
      return trace;
    }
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
      await this.#call(["tactical_configure", JSON.stringify(tacticalSchema)]);
      this.#configured = true;
    }
    return this.#call(args);
  }

  async #tactical(manifest, { chunk_index: index, digest }, start, seed, readExperience, modelBytes) {
    const { id, model_revision: revision, simulations, chunk_size: count } = manifest;
    const bytes = await readExperience(digest);
    const [version, manifestId, modelRevision, chunk, episodes] = JSON.parse(new TextDecoder().decode(bytes));
    if (version !== 1 || manifestId !== id || modelRevision !== revision || chunk !== index ||
        !Array.isArray(episodes) || episodes.length !== count ||
        !episodes.every((episode, offset) => Array.isArray(episode) && episode[0] === start + offset)) {
      throw new Error("The experience blob does not match this experiment and chunk.");
    }

    if (this.#closed) throw new Error("Replay worker closed");
    if (this.#modelRevision !== revision) {
      globalThis.spireTacticalPredict = createBrowserPredictor(modelBytes);
      this.#modelRevision = revision;
    }

    return ["trace", "tactical_self_play", seed, simulations, JSON.stringify(episodes[seed - start])];
  }

  close() {
    this.#closed = true;
    this.#abort.abort();
    this.#worker?.vm.deinit();
    if (this.#modelRevision) {
      delete globalThis.spireTacticalPredict;
      delete globalThis.spireStrategicPredict;
      this.#modelRevision = undefined;
    }
  }
}
