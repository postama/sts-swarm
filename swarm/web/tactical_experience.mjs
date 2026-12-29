const campaignTimeout = 30 * 60_000;

export class TacticalExperience {
  #slots = new Map();
  #closed = false;
  #engineVersion;
  #expectedWasmSha256;
  replacementBoots = 0;

  constructor({ engineVersion, expectedWasmSha256 } = {}) {
    this.#engineVersion = engineVersion;
    this.#expectedWasmSha256 = expectedWasmSha256;
  }

  #workerUrl() {
    if (this.#engineVersion) {
      return `/engine/${encodeURIComponent(this.#engineVersion)}/tactical_experience_worker.mjs`;
    }
    return "./tactical_experience_worker.mjs";
  }

  async attest() {
    if (this.#closed) throw new Error("Experience workers closed");
    return this.#send(0, { type: "attest" });
  }

  async run(slot, manifest, index, modelBytes) {
    for (let attempt = 0; ; attempt++) {
      if (this.#closed) throw new Error("Experience workers closed");
      try {
        return await this.#send(slot, { manifest, index, modelBytes });
      } catch (error) {
        if (attempt || this.#closed) throw error;
        this.replacementBoots++;
      }
    }
  }

  #send(slot, payload) {
    const entry = this.#slots.get(slot) ?? {
      worker: new Worker(this.#workerUrl(), { type: "module" }),
    };
    this.#slots.set(slot, entry);
    const { worker } = entry;
    const revision = payload.manifest?.model_revision;
    const warm = typeof revision === "string" && revision.length > 0 && entry.acknowledgedRevision === revision;
    const { modelBytes, ...rest } = payload;
    const message = {
      ...rest,
      ...(payload.manifest && !warm ? { modelBytes } : {}),
      engineVersion: this.#engineVersion,
      expectedWasmSha256: this.#expectedWasmSha256,
    };
    if (payload.manifest && !warm) entry.acknowledgedRevision = undefined;
    return new Promise((resolve, reject) => {
      const cleanup = () => {
        clearTimeout(timeout);
        worker.onmessage = worker.onerror = worker.onmessageerror = null;
        entry.fail = undefined;
      };
      const fail = (error) => {
        cleanup();
        this.#slots.delete(slot);
        worker.terminate();
        reject(error);
      };
      // A campaign can span many WASM calls, each with its own shorter deadline.
      const timeout = setTimeout(() => fail(new Error("Self-play worker timed out")), campaignTimeout);
      entry.fail = fail;
      worker.onerror = (event) => fail(new Error(event.message || "Self-play worker failed"));
      worker.onmessageerror = () => fail(new Error("Invalid self-play worker response"));
      worker.onmessage = ({ data }) => {
        if (data.error) {
          fail(new Error(data.error));
        } else {
          if (payload.manifest) {
            entry.acknowledgedRevision =
              typeof revision === "string" && revision.length > 0 && data.modelRevision === revision
                ? revision
                : undefined;
          }
          cleanup();
          resolve(data);
        }
      };
      try {
        worker.postMessage(message);
      } catch (error) {
        fail(error);
      }
    });
  }

  close() {
    this.#closed = true;
    for (const { worker, fail } of this.#slots.values()) {
      if (fail) fail(new Error("Experience workers closed"));
      else worker.terminate();
    }
    this.#slots.clear();
  }
}
