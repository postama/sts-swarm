import { sha256 } from "./blobs.mjs";
import { decode, encode } from "./protocol.mjs";

const encoder = new TextEncoder();
const decoder = new TextDecoder();
const tierOne = new Set(["manifest", "lifecycle", "result", "training"]);
const stores = ["tier1", "experience", "final_panels"];

function committed(transaction) {
  return new Promise((resolve, reject) => {
    transaction.oncomplete = resolve;
    transaction.onabort = () => reject(transaction.error ?? new Error("IndexedDB transaction aborted"));
  });
}

export class LocalStore {
  #database;
  #scope;
  #writes = Promise.resolve();

  constructor({ room, publicHex, engineVersion }) {
    this.#scope = [room, publicHex, engineVersion];
  }

  #open() {
    return this.#database ??= new Promise((resolve, reject) => {
      const request = indexedDB.open("spire-swarm", 4);
      request.onupgradeneeded = (event) => {
        const preserveExisting = event.oldVersion === 3;
        for (const name of stores) {
          if (request.result.objectStoreNames.contains(name)) {
            if (preserveExisting) continue;
            request.result.deleteObjectStore(name);
          }
          const records = request.result.createObjectStore(name, { keyPath: "key" });
          records.createIndex("scope", "scope");
        }
      };
      request.onerror = () => reject(request.error);
      request.onsuccess = () => {
        request.result.onversionchange = () => {
          request.result.close();
          this.#database = undefined;
        };
        resolve(request.result);
      };
    }).catch((error) => {
      this.#database = undefined;
      throw error;
    });
  }

  async getBlob(hash) {
    const db = await this.#open();
    const transaction = db.transaction("experience");
    const request = transaction.objectStore("experience").get([...this.#scope, hash]);
    await committed(transaction);
    const bytes = request.result?.bytes;
    if (bytes && await sha256(bytes) !== hash) throw new Error("Cached experience SHA-256 mismatch");
    return bytes;
  }

  putBlob(bytes) {
    return this.#write(async () => {
      const hash = await sha256(bytes);
      const db = await this.#open();
      const transaction = db.transaction("experience", "readwrite");
      try {
        transaction.objectStore("experience").put({ key: [...this.#scope, hash], scope: this.#scope, bytes });
        await committed(transaction);
        return hash;
      } catch (error) {
        if (error.name !== "QuotaExceededError") throw error;
        throw new DOMException("Browser storage quota reached while caching a swarm blob.", "QuotaExceededError");
      }
    });
  }

  deleteBlobs(hashes) {
    if (!hashes.length) return Promise.resolve();
    return this.#write(async () => {
      const db = await this.#open();
      const transaction = db.transaction("experience", "readwrite");
      const records = transaction.objectStore("experience");
      for (const hash of hashes) records.delete([...this.#scope, hash]);
      await committed(transaction);
    });
  }

  async load() {
    const db = await this.#open();
    const transaction = db.transaction("tier1");
    const request = transaction.objectStore("tier1").index("scope").getAll(this.#scope);
    await committed(transaction);
    const messages = await Promise.all(request.result.map(async ({ bytes, hash }) => {
      try {
        if (await sha256(bytes) !== hash) throw new Error("Cached swarm record SHA-256 mismatch");
        const message = decode(decoder.decode(bytes));
        if (!tierOne.has(message.type)) throw new Error("Invalid cached swarm record type");
        return message;
      } catch (reason) {
        console.warn("Rejected cached swarm record", reason);
        return null;
      }
    }));
    return messages.filter(Boolean);
  }

  #write(operation) {
    const write = this.#writes.then(operation);
    this.#writes = write.catch(() => {});
    return write;
  }

  persist(messages) {
    return this.#write(async () => {
      const latest = new Map();
      for (const message of messages) {
        const { type, chunk_index, revision, id, manifest_id } = message;
        if (!tierOne.has(type)) throw new Error("Invalid cached swarm record type");
        const key = [...this.#scope, type, id ?? manifest_id, chunk_index ?? 0];
        const identity = JSON.stringify(key);
        const prior = latest.get(identity);
        if (!prior || revision > prior.message.revision) latest.set(identity, { key, message });
      }
      const entries = await Promise.all([...latest.values()].map(async ({ key, message }) => {
        const bytes = encoder.encode(encode(message));
        return { key, scope: this.#scope, revision: message.revision, bytes, hash: await sha256(bytes) };
      }));
      const db = await this.#open();
      const transaction = db.transaction("tier1", "readwrite");
      const records = transaction.objectStore("tier1");
      for (const entry of entries) {
        const prior = records.get(entry.key);
        prior.onsuccess = () => {
          if (!prior.result || entry.revision > prior.result.revision) records.put(entry);
        };
      }
      await committed(transaction);
    });
  }

  async loadFinalPanels() {
    const db = await this.#open();
    const transaction = db.transaction("final_panels");
    const request = transaction.objectStore("final_panels").index("scope").getAll(this.#scope);
    await committed(transaction);
    const records = await Promise.all(request.result.map(async ({ bytes, hash }) => {
      try {
        if (await sha256(bytes) !== hash) throw new Error("Cached final panel SHA-256 mismatch");
        const parsed = JSON.parse(decoder.decode(bytes));
        if (!parsed || typeof parsed !== "object" || typeof parsed.series_id !== "string" || !parsed.panel) {
          throw new Error("Invalid cached final panel record");
        }
        return parsed;
      } catch (reason) {
        console.warn("Rejected cached final panel record", reason);
        return null;
      }
    }));
    return records.filter(Boolean);
  }

  putFinalPanel(record) {
    if (!record || typeof record.series_id !== "string" || !record.panel) {
      return Promise.reject(new Error("Invalid final panel record"));
    }
    return this.#write(async () => {
      const bytes = encoder.encode(JSON.stringify(record));
      const hash = await sha256(bytes);
      const key = [...this.#scope, record.series_id];
      const db = await this.#open();
      const transaction = db.transaction("final_panels", "readwrite");
      const records = transaction.objectStore("final_panels");
      let outcome = { written: true, record };
      const prior = records.get(key);
      prior.onsuccess = () => {
        if (prior.result?.bytes) {
          try {
            const existing = JSON.parse(decoder.decode(prior.result.bytes));
            if (existing?.comparison) {
              outcome = { written: false, record: existing };
              return;
            }
          } catch {
            // Corrupt prior record can be replaced.
          }
        }
        records.put({ key, scope: this.#scope, bytes, hash });
      };
      await committed(transaction);
      return outcome;
    });
  }

  clear() {
    return this.#deleteRecords(this.#scope, () => true);
  }

  prune() {
    const [room, publicHex, engineVersion] = this.#scope;
    // IndexedDB sorts string engine versions before the array key type.
    const range = IDBKeyRange.bound([room, publicHex], [room, publicHex, []]);
    return this.#deleteRecords(range, (scope) => scope[2] !== engineVersion);
  }

  #deleteRecords(scope, shouldDelete) {
    return this.#write(async () => {
      const db = await this.#open();
      const transaction = db.transaction(stores, "readwrite");
      for (const name of stores) {
        const records = transaction.objectStore(name);
        const request = records.index("scope").openKeyCursor(scope);
        request.onsuccess = () => {
          const cursor = request.result;
          if (!cursor) return;
          if (shouldDelete(cursor.key)) records.delete(cursor.primaryKey);
          cursor.continue();
        };
      }
      await committed(transaction);
    });
  }
}
