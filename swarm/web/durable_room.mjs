import { decode, encode } from "./protocol.mjs";

const encoder = new TextEncoder();

async function sha256(bytes) {
  const hash = await crypto.subtle.digest("SHA-256", bytes);
  return Array.from(new Uint8Array(hash), (byte) => byte.toString(16).padStart(2, "0")).join("");
}

export class DurableRoom {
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
    const messages = await Promise.all(Object.values(index).map(async (hash) => {
      const blob = await this.#request(`/blobs/${hash}`, "GET");
      if (!blob.ok) throw new Error(`Durable blob returned HTTP ${blob.status}`);
      const bytes = await blob.arrayBuffer();
      if (await sha256(bytes) !== hash) throw new Error("Durable blob hash mismatch");
      return decode(new TextDecoder().decode(bytes));
    }));
    return messages;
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
