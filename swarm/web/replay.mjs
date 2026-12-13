import { sha256 } from "./blobs.mjs";
import { readCampaignExperience } from "./campaign_experience.mjs";
import { runCampaign } from "./campaign_rollout.mjs";
import { playbackRustCampaign } from "./rust_engine.mjs";

export class ReplayWorker {
  #modelRevision;
  #modelBytes;
  #abort = new AbortController();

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
      const modelBytes = await this.#loadModel(manifest, readBlob, signal);
      const { trace } = await runCampaign(seed, manifest.simulations, {
        digest: expected, signal, onFloor, ascension, evaluation, character, modelBytes,
      });
      if (trace.error) throw new Error(trace.error);
      return trace;
    }
    const strategic = episode.summary.truncated ? episode.strategic : episode.strategic.map((row) => row[1]);
    const combats = episode.tactical.map((combat) => combat.selected ?? combat.frames.map((row) => row[2]));
    const trace = await playbackRustCampaign({
      seed,
      character,
      ascension,
      payload: [strategic, combats, episode.summary],
    });
    signal.throwIfAborted();
    if (trace.error) throw new Error(trace.error);
    return trace;
  }

  async #loadModel(manifest, readBlob, signal) {
    const { model_revision: revision } = manifest;
    signal.throwIfAborted();
    if (this.#modelRevision === revision && this.#modelBytes) return this.#modelBytes;
    const bytes = await readBlob(revision);
    signal.throwIfAborted();
    this.#modelBytes = bytes instanceof ArrayBuffer ? new Uint8Array(bytes) : bytes;
    this.#modelRevision = revision;
    return this.#modelBytes;
  }

  close() {
    this.#abort.abort();
    this.#modelRevision = undefined;
    this.#modelBytes = undefined;
  }
}
