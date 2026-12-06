import { sha256 } from "./blobs.mjs";
import { readCampaignExperience, validActionIndex } from "./campaign_experience.mjs";
import { runCampaign, watchCampaignFloors } from "./campaign_rollout.mjs";
import { campaignSchemaFor, configureCampaignPredictor } from "./campaign_model.mjs";
import { createBrowserPredictor } from "./browser_model.mjs";
import { tacticalSchemaFor } from "./tactical_schema.mjs";
import { createWorker } from "./worker_pool.mjs";

class ReplayWorkerExited extends Error {}

export class ReplayWorker {
  #worker;
  #modelRevision;
  #configured = false;
  #schema;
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

  async inspect(manifest, result, seed, readBlob, { mode = "playback", signal, onFloor } = {}) {
    signal = AbortSignal.any([this.#abort.signal, ...(signal ? [signal] : [])]);
    signal.throwIfAborted();
    const { chunk_size: count, start_seed, workload, ascension = 0, phase, character } = manifest;
    const { chunk_index: index, digest } = result;
    const start = start_seed + index * count;
    if (!Number.isSafeInteger(seed) || seed < start || seed - start >= count) {
      throw new Error("Choose a seed in this chunk.");
    }

    const evaluation = phase === "eval";
    let args = ["trace", workload, seed, start, count, digest, ascension];
    if (workload === "tactical_self_play" || workload === "campaign_self_play") {
      const bytes = await readBlob(digest);
      if (await sha256(bytes) !== digest) throw new Error("Experience SHA-256 mismatch.");
      signal.throwIfAborted();
      if (workload === "tactical_self_play") {
        const episode = this.#tacticalEpisode(bytes, manifest, index, start, seed);
        if (mode === "verify") {
          await this.#configureModel(manifest, readBlob, signal);
          args = ["trace", workload, seed, manifest.simulations, JSON.stringify(episode), ascension, evaluation];
        } else {
          const [, hp, decisions, value, payload] = episode;
          const selected = value === null ? payload : payload[1].map((row) => row[2]);
          args = ["playback", workload, seed, JSON.stringify([selected, { hp, decisions, value }]), ascension];
        }
      } else {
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
        args = ["playback", workload, seed, JSON.stringify([strategic, combats, episode.summary]), ascension, character];
      }
      if (mode !== "verify") onFloor = undefined;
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
    if (args[0] === "trace" && args[1] === "tactical_self_play" && !this.#configured) {
      await this.#call(["tactical_configure", JSON.stringify(this.#schema)], signal);
      this.#configured = true;
    }
    return this.#call(args, signal, onFloor);
  }

  #tacticalEpisode(bytes, { id, model_revision: revision, chunk_size: count }, index, start, seed) {
    const [version, manifestId, modelRevision, chunk, episodes] = JSON.parse(new TextDecoder().decode(bytes));
    if (version !== 3 || manifestId !== id || modelRevision !== revision || chunk !== index ||
        !Array.isArray(episodes) || episodes.length !== count ||
        !episodes.every((episode, offset) => Array.isArray(episode) && episode[0] === start + offset)) {
      throw new Error("The experience blob does not match this experiment and chunk.");
    }

    const episode = episodes[seed - start];
    const [, hp, decisions, value, payload] = episode;
    const validIndices = value === null
      ? Array.isArray(payload) && payload.length === decisions &&
        payload.every((selected) => Number.isInteger(selected) && selected >= 0)
      : Array.isArray(payload?.[1]) && payload[1].length === decisions &&
        payload[1].every(([frame, , selected]) => validActionIndex(selected, frame));
    if (!Number.isInteger(hp) || hp < 0 || !validIndices) {
      throw new Error("Invalid Tactical episode summary or action indices.");
    }
    return episode;
  }

  async #configureModel(manifest, readBlob, signal) {
    const { model_revision: revision, workload, width, heads, layers } = manifest;
    signal.throwIfAborted();
    if (this.#modelRevision === revision && this.#schema.width === width &&
        this.#schema.heads === heads && this.#schema.layers === layers) return;
    const bytes = await readBlob(revision);
    signal.throwIfAborted();
    const campaign = workload === "campaign_self_play";
    const schema = campaign ? campaignSchemaFor(manifest) : tacticalSchemaFor(manifest);
    if (campaign) configureCampaignPredictor(bytes, schema);
    else globalThis.spireTacticalPredict = createBrowserPredictor(bytes, schema);
    this.#schema = schema;
    this.#configured = false;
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
