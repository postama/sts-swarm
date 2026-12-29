import { sha256 } from "./blobs.mjs";

export class ReplayWorker {
  #worker;
  #nextId = 1;
  #queue = Promise.resolve();
  #engineVersion;
  #expectedWasmSha256;
  #modelRevision;
  #modelBytes;
  #abort = new AbortController();

  constructor({ engineVersion, expectedWasmSha256 } = {}) {
    this.#engineVersion = engineVersion;
    this.#expectedWasmSha256 = expectedWasmSha256;
  }

  #workerUrl() {
    if (this.#engineVersion) {
      return `/engine/${encodeURIComponent(this.#engineVersion)}/replay_worker.mjs`;
    }
    return "./replay_worker.mjs";
  }

  inspect(manifest, result, seed, readBlob, { mode = "playback", signal } = {}) {
    const composed = AbortSignal.any([this.#abort.signal, ...(signal ? [signal] : [])]);
    const run = this.#queue.then(() =>
      this.#inspect(manifest, result, seed, readBlob, { mode, signal: composed }),
    );
    this.#queue = run.catch(() => {});
    return run;
  }

  async #inspect(manifest, result, seed, readBlob, { mode, signal }) {
    signal.throwIfAborted();
    const { start_seed } = manifest;
    const { chunk_index: index, digest } = result;
    if (seed !== start_seed + index) {
      throw new Error("Choose a seed in this chunk.");
    }

    const bytes = await readBlob(digest, signal);
    signal.throwIfAborted();
    if (await sha256(bytes) !== digest) throw new Error("Experience SHA-256 mismatch.");
    signal.throwIfAborted();

    let modelBytes;
    if (mode === "verify") {
      modelBytes = await this.#loadModel(manifest, readBlob, signal);
    }
    const trace = await this.#runInWorker({
      mode,
      bytes,
      manifest,
      result,
      seed,
      modelBytes,
      engineVersion: this.#engineVersion,
      expectedWasmSha256: this.#expectedWasmSha256,
    }, { signal });
    signal.throwIfAborted();
    if (trace.error) throw new Error(trace.error);
    return trace;
  }

  #runInWorker(message, { signal }) {
    signal.throwIfAborted();
    const worker = this.#worker ?? (this.#worker = new Worker(this.#workerUrl(), { type: "module" }));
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
    const bytes = await readBlob(revision, signal);
    signal.throwIfAborted();
    const modelBytes = bytes instanceof ArrayBuffer ? new Uint8Array(bytes) : bytes;
    if (await sha256(modelBytes) !== revision) throw new Error("Model SHA-256 mismatch.");
    signal.throwIfAborted();
    this.#modelBytes = modelBytes;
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
