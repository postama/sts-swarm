import { sha256 } from "./blobs.mjs";
import { readCampaignExperience } from "./campaign_experience.mjs";
import { runCampaign } from "./campaign_rollout.mjs";
import { campaignSchemaFor, configureCampaignPredictor } from "./campaign_model.mjs";
import { createWorker } from "./worker_pool.mjs";

class ReplayWorkerExited extends Error {}

export class ReplayWorker {
  #worker;
  #modelRevision;
  #schema;
  #abort = new AbortController();

  async #call(args, signal) {
    signal.throwIfAborted();
    const worker = this.#worker ?? await createWorker();
    const terminate = () => worker.vm.deinit();
    signal.addEventListener("abort", terminate, { once: true });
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
      signal.throwIfAborted();
      console.warn("Replay worker failed", reason, worker.diagnostics());
      const Failure = reason.t === "vm:exited" ? ReplayWorkerExited : Error;
      throw new Failure("Replay worker stopped. Try replaying this seed again.", { cause: reason });
    } finally {
      signal.removeEventListener("abort", terminate);
    }
  }

  async inspect(manifest, result, seed, readBlob, { mode = "playback", signal, onFloor } = {}) {
    signal = AbortSignal.any([this.#abort.signal, ...(signal ? [signal] : [])]);
    signal.throwIfAborted();
    const { start_seed, ascension = 0, phase, character } = manifest;
    const { chunk_index: index, digest } = result;
    if (seed !== start_seed + index) {
      throw new Error("Choose a seed in this chunk.");
    }

    const evaluation = phase === "eval";
    const bytes = await readBlob(digest);
    if (await sha256(bytes) !== digest) throw new Error("Experience SHA-256 mismatch.");
    signal.throwIfAborted();
    const episode = await readCampaignExperience(bytes, manifest, result);
    if (mode === "verify") {
      const expected = await sha256(new TextEncoder().encode(episode.raw));
      await this.#configureModel(manifest, readBlob, signal);
      const { trace } = await runCampaign(seed, manifest.simulations, {
        digest: expected, signal, onFloor, schema: this.#schema, ascension, evaluation, character,
      });
      if (trace.error) throw new Error(trace.error);
      return trace;
    }
    const strategic = episode.summary.truncated ? episode.strategic : episode.strategic.map((row) => row[1]);
    const combats = episode.tactical.map((combat) => combat.selected ?? combat.frames.map((row) => row[2]));
    const args = ["playback", "campaign_self_play", seed, JSON.stringify([strategic, combats, episode.summary]), ascension, character];
    let json;
    try {
      json = await this.#call(args, signal);
    } catch (reason) {
      if (!(reason instanceof ReplayWorkerExited) || signal.aborted) throw reason;
      // Popcorn's heap can be exhausted after several large replays. Retry on a fresh VM.
      json = await this.#call(args, signal);
    }
    signal.throwIfAborted();
    const trace = JSON.parse(json);
    if (trace.error) throw new Error(trace.error);
    return trace;
  }

  async #configureModel(manifest, readBlob, signal) {
    const { model_revision: revision, width, heads, layers } = manifest;
    signal.throwIfAborted();
    if (this.#modelRevision === revision && this.#schema.width === width &&
        this.#schema.heads === heads && this.#schema.layers === layers) return;
    const bytes = await readBlob(revision);
    signal.throwIfAborted();
    const schema = campaignSchemaFor(manifest);
    configureCampaignPredictor(bytes, schema);
    this.#schema = schema;
    this.#modelRevision = revision;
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
