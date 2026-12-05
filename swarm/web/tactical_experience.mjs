export class TacticalExperience {
  #workers = new Map();

  constructor(provider = "wasm") {
    this.provider = provider;
  }

  async run(slot, base, storage, manifest, index, modelBytes) {
    const worker = this.#workers.get(slot) ??
      new Worker("./tactical_experience_worker.mjs", { type: "module" });
    this.#workers.set(slot, worker);

    const { bytes, summary } = await new Promise((resolve, reject) => {
      worker.onmessage = ({ data }) => data.error ? reject(new Error(data.error)) : resolve(data);
      worker.onerror = (event) => {
        worker.terminate();
        this.#workers.delete(slot);
        reject(new Error(event.message));
      };
      worker.postMessage({ base: base.href, manifest, index, provider: this.provider, modelBytes });
    });

    const digest = await storage.putBlob(bytes);
    return { digest, ...summary };
  }

  close() {
    for (const worker of this.#workers.values()) worker.terminate();
    this.#workers.clear();
  }
}
