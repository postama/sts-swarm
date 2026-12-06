import { readBlob, sha256 } from "./blobs.mjs";
import { encode, validate } from "./protocol.mjs";

const encoder = new TextEncoder();
const decoder = new TextDecoder();

export class DurableRoom {
  #blobs = new Map();
  #unavailable = false;

  constructor(signaling, authority, engineVersion) {
    this.base = new URL(signaling);
    this.base.protocol = signaling.protocol === "wss:" ? "https:" : "http:";
    this.authority = authority;
    this.engineVersion = engineVersion;
    this.index = `${this.base.pathname}/index`;
  }

  get unavailable() {
    return this.#unavailable;
  }

  async #request(path, method, body, timeout = 5000) {
    if (this.#unavailable) return null;
    const url = new URL(path, this.base);
    if (path.startsWith(this.index)) url.searchParams.set("admin", this.authority.publicHex);
    const response = await fetch(url, {
      method, body, signal: AbortSignal.timeout(timeout), cache: "no-store",
    });
    if (response.status === 501) this.#unavailable = true;
    return this.#unavailable ? null : response;
  }

  async load() {
    const response = await this.#request(this.index, "GET");
    if (!response || response.status === 404) return null;
    if (!response.ok) throw new Error(`Durable index returned HTTP ${response.status}`);
    const index = await response.json();
    const hashes = [...new Set(Object.values(index))];
    const messages = await Promise.all(hashes.map((hash) => this.#loadBlob(hash)));
    const current = new Set(hashes);
    for (const hash of this.#blobs.keys()) {
      if (!current.has(hash)) this.#blobs.delete(hash);
    }
    return messages.filter(Boolean);
  }

  async #loadBlob(hash) {
    if (this.#blobs.has(hash)) return this.#blobs.get(hash);
    const bytes = await readBlob(this.base, hash);
    const value = JSON.parse(decoder.decode(bytes));
    const stale = value?.type === "manifest" && this.engineVersion && value.engine_version !== this.engineVersion;
    const message = stale ? null : validate(value);
    this.#blobs.set(hash, message);
    return message;
  }

  async putBlob(bytes) {
    const hash = await sha256(bytes);
    const blob = await this.#request(`/blobs/${hash}`, "PUT", bytes, 60_000);
    if (!blob) return null;
    if (!blob.ok) throw new Error(`Durable blob write returned HTTP ${blob.status}`);
    return hash;
  }

  async persist(message) {
    if (this.#unavailable) return false;
    const hash = await this.putBlob(encoder.encode(encode(message)));
    if (!hash) return false;
    const id = message.id ?? message.manifest_id;
    const suffix = message.type === "result" ? `/${message.chunk_index}` :
      message.type === "lifecycle" ? "/lifecycle" : "";
    const response = await this.#request(`${this.index}/${id}${suffix}`, "PUT", hash);
    if (!response) return false;
    if (response.status === 409 && await response.text() === "Experience blob missing") return false;
    if (!response.ok) throw new Error(`Durable index write returned HTTP ${response.status}`);
    return true;
  }
}
