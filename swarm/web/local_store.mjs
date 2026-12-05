import { sha256 } from "./blobs.mjs";
import { decode, encode } from "./protocol.mjs";

const encoder = new TextEncoder();
const decoder = new TextDecoder();
const tierOne = new Set(["manifest", "lifecycle", "result"]);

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

  constructor({ room, publicHex }) {
    this.#scope = [room, publicHex];
  }

  #open() {
    return this.#database ??= new Promise((resolve, reject) => {
      const request = indexedDB.open("spire-swarm", 1);
      request.onupgradeneeded = () => {
        const records = request.result.createObjectStore("tier1", { keyPath: "key" });
        records.createIndex("scope", "scope");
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

  persist(...messages) {
    return this.#write(async () => {
      const entries = await Promise.all(messages.map(async (message) => {
        const { type, chunk_index, revision, id, manifest_id } = message;
        if (!tierOne.has(type)) throw new Error("Invalid cached swarm record type");
        const bytes = encoder.encode(encode(message));
        return {
          key: [...this.#scope, type, id ?? manifest_id, chunk_index ?? 0],
          scope: this.#scope, revision, bytes, hash: await sha256(bytes),
        };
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

  clear() {
    return this.#write(async () => {
      const db = await this.#open();
      const transaction = db.transaction("tier1", "readwrite");
      const records = transaction.objectStore("tier1");
      const request = records.index("scope").openKeyCursor(this.#scope);
      request.onsuccess = () => {
        const cursor = request.result;
        if (!cursor) return;
        records.delete(cursor.primaryKey);
        cursor.continue();
      };
      await committed(transaction);
    });
  }
}
