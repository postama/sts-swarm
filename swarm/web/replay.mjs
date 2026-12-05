import { strategicSchema } from "./strategic_schema.mjs";
import { sha256 } from "./blobs.mjs";
import { readCampaignExperience } from "./campaign_experience.mjs";
import { runCampaign, watchCampaignFloors } from "./campaign_rollout.mjs";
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

  async #call(args, signal, onFloor) {
    signal.throwIfAborted();
    const worker = this.#worker ?? await createWorker();
    const terminate = () => worker.vm.deinit();
    signal.addEventListener("abort", terminate, { once: true });
    const unsubscribe = watchCampaignFloors(worker.vm, signal, onFloor);
    try {
      signal.throwIfAborted();
      if (!this.#worker) {
        await worker.vm.boot();
        signal.throwIfAborted();
        this.#worker = worker;
      }
      return await worker.vm.call("spire_swarm_worker", args, { timeoutMs: 180_000 });
    } catch (reason) {
      terminate();
      this.#worker = undefined;
      this.#configured = false;
      signal.throwIfAborted();
      console.warn("Replay worker failed", reason, worker.diagnostics());
      const Failure = reason.t === "vm:exited" ? ReplayWorkerExited : Error;
      throw new Failure("Replay worker stopped. Try replaying this seed again.", { cause: reason });
    } finally {
      unsubscribe?.();
      signal.removeEventListener("abort", terminate);
    }
  }

  async inspect(manifest, result, seed, readExperience, modelBytes, { signal, onFloor } = {}) {
    signal = AbortSignal.any([this.#abort.signal, ...(signal ? [signal] : [])]);
    signal.throwIfAborted();
    const { chunk_size: count, start_seed, workload } = manifest;
    const { chunk_index: index, digest } = result;
    const start = start_seed + index * count;
    if (!Number.isSafeInteger(seed) || seed < start || seed - start >= count) {
      throw new Error("Choose a seed in this chunk.");
    }

    let args = ["trace", workload, seed, start, count, digest];
    if (workload === "tactical_self_play") {
      args = await this.#tactical(manifest, result, start, seed, readExperience, modelBytes, signal);
    } else if (workload === "campaign_self_play") {
      const episode = await readCampaignExperience(await readExperience(digest), manifest, result);
      const expected = await sha256(new TextEncoder().encode(episode.raw));
      signal.throwIfAborted();
      if (this.#modelRevision !== manifest.model_revision) {
        configureCampaignPredictor(modelBytes);
        this.#modelRevision = manifest.model_revision;
      }
      const { trace } = await runCampaign(seed, manifest.simulations, expected, signal, onFloor);
      if (trace.error) throw new Error(trace.error);
      return trace;
    }
    let delivered = 0;
    const attempt = () => {
      let seen = 0;
      return this.#replay(args, signal, onFloor && ((floor) => {
        // A fresh VM replays the same prefix after an allocator exit.
        if (++seen <= delivered) return;
        delivered = seen;
        onFloor(floor);
      }));
    };
    let json;
    try {
      json = await attempt();
    } catch (reason) {
      if (!(reason instanceof ReplayWorkerExited) || signal.aborted) throw reason;
      // Popcorn's heap can be exhausted after several large replays. Reuse the
      // loaded model, but make the next attempt on a fresh VM.
      json = await attempt();
    }
    signal.throwIfAborted();
    const trace = JSON.parse(json);
    if (trace.error) throw new Error(trace.error);
    return trace;
  }

  async #replay(args, signal, onFloor) {
    if (args[1] === "tactical_self_play" && !this.#configured) {
      await this.#call(["tactical_configure", JSON.stringify({ ...tacticalSchema, strategic: strategicSchema })], signal);
      this.#configured = true;
    }
    return this.#call(args, signal, onFloor);
  }

  async #tactical(manifest, { chunk_index: index, digest }, start, seed, readExperience, modelBytes, signal) {
    const { id, model_revision: revision, simulations, chunk_size: count } = manifest;
    const bytes = await readExperience(digest);
    const [version, manifestId, modelRevision, chunk, episodes] = JSON.parse(new TextDecoder().decode(bytes));
    if (version !== 3 || manifestId !== id || modelRevision !== revision || chunk !== index ||
        !Array.isArray(episodes) || episodes.length !== count ||
        !episodes.every((episode, offset) => Array.isArray(episode) && episode[0] === start + offset)) {
      throw new Error("The experience blob does not match this experiment and chunk.");
    }

    signal.throwIfAborted();
    if (this.#modelRevision !== revision) {
      globalThis.spireTacticalPredict = createBrowserPredictor(modelBytes);
      this.#modelRevision = revision;
    }

    return ["trace", "tactical_self_play", seed, simulations, JSON.stringify(episodes[seed - start])];
  }

  close() {
    this.#abort.abort();
    this.#worker?.vm.deinit();
    if (this.#modelRevision) {
      delete globalThis.spireTacticalPredict;
      delete globalThis.spireStrategicPredict;
      this.#modelRevision = undefined;
    }
  }
}
