import { sha256 } from "./blobs.mjs";
import { readCampaignExperience } from "./campaign_experience.mjs";

export class ReplayWorker {
  #worker;
  #nextId = 1;
  #modelRevision;
  #modelBytes;
  #abort = new AbortController();

  async inspect(manifest, result, seed, readBlob, { mode = "playback", signal, onFloor } = {}) {
    signal = AbortSignal.any([this.#abort.signal, ...(signal ? [signal] : [])]);
    signal.throwIfAborted();
    const { start_seed, ascension = 0, phase, character, width, heads, layers } = manifest;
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
      const trace = await this.#runInWorker({
        mode: "verify",
        seed,
        simulations: manifest.simulations,
        digest: expected,
        ascension,
        evaluation,
        character,
        width,
        heads,
        layers,
        modelBytes,
      }, { signal, onFloor });
      if (trace.error) throw new Error(trace.error);
      return trace;
    }
    const strategic = episode.summary.truncated ? episode.strategic : episode.strategic.map((row) => row[1]);
    const combats = episode.tactical.map((combat) => combat.selected ?? combat.frames.map((row) => row[2]));
    const trace = await this.#runInWorker({
      mode: "playback",
      seed,
      character,
      ascension,
      payload: [strategic, combats, episode.summary],
    }, { signal, onFloor });
    signal.throwIfAborted();
    if (trace.error) throw new Error(trace.error);
    return trace;
  }

  #runInWorker(message, { signal, onFloor }) {
    signal.throwIfAborted();
    const worker = this.#worker ?? (this.#worker = new Worker("./replay_worker.mjs", { type: "module" }));
    const id = this.#nextId++;
    return new Promise((resolve, reject) => {
      const cleanup = () => {
        signal.removeEventListener("abort", onAbort);
        worker.onmessage = worker.onerror = worker.onmessageerror = null;
      };
      const terminateAndReject = (error) => {
        cleanup();
        if (this.#worker === worker) this.#worker = undefined;
        worker.terminate();
        reject(error);
      };
      const onAbort = () => terminateAndReject(signal.reason ?? new DOMException("Aborted", "AbortError"));
      signal.addEventListener("abort", onAbort, { once: true });
      worker.onerror = (event) => terminateAndReject(new Error(event.message || "Replay worker failed"));
      worker.onmessageerror = () => terminateAndReject(new Error("Invalid replay worker response"));
      worker.onmessage = ({ data }) => {
        if (data?.id !== id) return;
        if (data.floor !== undefined) {
          onFloor?.(data.floor);
          return;
        }
        if (data.error) {
          terminateAndReject(new Error(data.error));
          return;
        }
        if (data.hookName && typeof data.elapsedMs === "number") {
          globalThis.__spireRustEngineHook?.(data.hookName, data.elapsedMs);
        }
        cleanup();
        resolve(data.trace);
      };
      try {
        worker.postMessage({ id, ...message });
      } catch (error) {
        terminateAndReject(error);
      }
    });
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
    this.#worker?.terminate();
    this.#worker = undefined;
    this.#modelRevision = undefined;
    this.#modelBytes = undefined;
  }
}
