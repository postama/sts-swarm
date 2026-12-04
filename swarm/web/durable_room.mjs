import { decode, encode } from "./protocol.mjs";

const encoder = new TextEncoder();
const decoder = new TextDecoder();

async function sha256(bytes) {
  const hash = await crypto.subtle.digest("SHA-256", bytes);
  return Array.from(new Uint8Array(hash), (byte) => byte.toString(16).padStart(2, "0")).join("");
}

export class DurableRoom {
  #blobs = new Map();

  constructor(signaling, authority) {
    this.base = new URL(signaling);
    this.base.protocol = signaling.protocol === "wss:" ? "https:" : "http:";
    this.authority = authority;
    this.index = `${this.base.pathname}/index`;
  }

  async #request(path, method, body) {
    const url = new URL(path, this.base);
    if (path.startsWith(this.index)) url.searchParams.set("admin", this.authority.publicHex);
    return fetch(url, {
      method, body, signal: AbortSignal.timeout(5000), cache: "no-store",
    });
  }

  async load() {
    const response = await this.#request(this.index, "GET");
    if ([404, 501].includes(response.status)) return null;
    if (!response.ok) throw new Error(`Durable index returned HTTP ${response.status}`);
    const index = await response.json();
    const hashes = [...new Set(Object.values(index))];
    const messages = await Promise.all(hashes.map((hash) => this.#loadBlob(hash)));
    const current = new Set(hashes);
    for (const hash of this.#blobs.keys()) {
      if (!current.has(hash)) this.#blobs.delete(hash);
    }
    return messages;
  }

  async #loadBlob(hash) {
    if (this.#blobs.has(hash)) return this.#blobs.get(hash);
    if (typeof hash !== "string" || !/^[0-9a-f]{64}$/.test(hash)) {
      throw new Error("Invalid durable blob address");
    }
    const blob = await this.#request(`/blobs/${hash}`, "GET");
    if (!blob.ok) throw new Error(`Durable blob returned HTTP ${blob.status}`);
    const bytes = await blob.arrayBuffer();
    if (await sha256(bytes) !== hash) throw new Error("Durable blob hash mismatch");
    const message = decode(decoder.decode(bytes));
    this.#blobs.set(hash, message);
    return message;
  }

  async persist(message) {
    const bytes = encoder.encode(encode(message));
    const hash = await sha256(bytes);
    const blob = await this.#request(`/blobs/${hash}`, "PUT", bytes);
    if (!blob.ok) throw new Error(`Durable blob write returned HTTP ${blob.status}`);
    const id = message.id ?? message.manifest_id;
    const suffix = message.type === "result" ? `/${message.chunk_index}` :
      message.type === "lifecycle" ? "/lifecycle" : "";
    const response = await this.#request(`${this.index}/${id}${suffix}`, "PUT", hash);
    if (!response.ok) throw new Error(`Durable index write returned HTTP ${response.status}`);
  }
}
