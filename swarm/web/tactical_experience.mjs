const tacticalEpisodeTimeout = 300_000;
const campaignTimeout = 30 * 60_000;

export class TacticalExperience {
  #slots = new Map();
  #closed = false;
  replacementBoots = 0;

  async run(slot, manifest, index, modelBytes) {
    for (let attempt = 0; ; attempt++) {
      if (this.#closed) throw new Error("Experience workers closed");
      try {
        return await this.#run(slot, manifest, index, modelBytes);
      } catch (error) {
        if (attempt || this.#closed) throw error;
        this.replacementBoots++;
      }
    }
  }

  #run(slot, manifest, index, modelBytes) {
    const entry = this.#slots.get(slot) ?? {
      worker: new Worker("./tactical_experience_worker.mjs", { type: "module" }),
    };
    this.#slots.set(slot, entry);
    const { worker } = entry;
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
      const budget = manifest.workload === "campaign_self_play" ? campaignTimeout : manifest.chunk_size * tacticalEpisodeTimeout;
      const timeout = setTimeout(() => fail(new Error("Self-play worker timed out")), budget);
      entry.fail = fail;
      worker.onerror = (event) => fail(new Error(event.message || "Self-play worker failed"));
      worker.onmessageerror = () => fail(new Error("Invalid self-play worker response"));
      worker.onmessage = ({ data }) => {
        if (data.error) {
          fail(new Error(data.error));
        } else {
          cleanup();
          resolve(data);
        }
      };
      try {
        worker.postMessage({ manifest, index, modelBytes });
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
