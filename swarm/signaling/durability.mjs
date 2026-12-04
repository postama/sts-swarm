import { sha256 } from "../web/blobs.mjs";
import { decode, ManifestState, pinAuthority, sameManifest, sameSummary, verifyAdmin } from "../web/protocol.mjs";

const hashPattern = "[0-9a-f]{64}";
const blobRoute = new RegExp(`^/blobs/(${hashPattern})$`);
const hashFormat = new RegExp(`^${hashPattern}$`);
const indexRoute = /^\/rooms\/([A-Za-z0-9_-]{1,64})\/index(?:\/([A-Za-z0-9_.:-]{1,128})(?:\/(0|[1-9][0-9]{0,3}|lifecycle))?)?$/;
const maxBlobBytes = 16 * 1024 * 1024;
const maxMessageBytes = 16 * 1024;
const decoder = new TextDecoder();

export function durabilityPath(path) {
  return blobRoute.test(path) || indexRoute.test(path);
}

export { sha256 };

export const publicApiHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Methods": "GET, PUT, OPTIONS",
  "Access-Control-Allow-Headers": "content-type",
  "Cross-Origin-Resource-Policy": "cross-origin",
  "Cache-Control": "no-store",
};

async function readBytes(body, limit) {
  const chunks = [];
  let size = 0;
  for await (const chunk of body ?? []) {
    size += chunk.length;
    if (size > limit) return null;
    chunks.push(chunk);
  }
  const bytes = new Uint8Array(size);
  let offset = 0;
  for (const chunk of chunks) {
    bytes.set(chunk, offset);
    offset += chunk.length;
  }
  return bytes;
}

async function indexedBlob(store, key) {
  const pointer = await store.get(key);
  return pointer && store.get(`blobs/${decoder.decode(pointer)}`);
}

function equivalent(left, right) {
  if (left.type === "manifest") return sameManifest(left, right);
  return left.digest === right.digest && sameSummary(left.summary, right.summary);
}

export async function handleDurability(request, store) {
  const respond = (body, status, contentType = "text/plain") =>
    new Response(body, { status, headers: { ...publicApiHeaders, "Content-Type": contentType } });
  if (!store) return respond("Durability disabled", 501);
  if (request.method === "OPTIONS") return respond(null, 204);
  const url = new URL(request.url);
  const path = url.pathname;
  const blob = blobRoute.exec(path);
  try {
    if (blob) {
      const [, hash] = blob;
      const key = `blobs/${hash}`;
      if (request.method === "GET") {
        const existing = await store.get(key);
        return existing ? respond(existing, 200, "application/octet-stream") : respond("Blob missing", 404);
      }
      if (request.method === "PUT") {
        const bytes = await readBytes(request.body, maxBlobBytes);
        if (!bytes) return respond("Blob too large", 413);
        if (await sha256(bytes) !== hash) return respond("SHA-256 mismatch", 400);
        await store.create(key, bytes);
        return respond(null, 204);
      }
    } else {
      const [, room, id, entry] = indexRoute.exec(path);
      const publicKey = url.searchParams.get("admin");
      let authority;
      try {
        authority = await pinAuthority(room, publicKey);
      } catch (error) {
        return respond(String(error), 400);
      }
      const prefix = `rooms/${room}/v3/${authority.publicHex}/`;
      if (request.method === "GET" && !id) {
        const entries = await store.list(prefix);
        return respond(JSON.stringify(Object.fromEntries(entries)), 200, "application/json");
      }
      if (request.method === "PUT" && id && id !== "." && id !== "..") {
        const pointer = await readBytes(request.body, 64);
        const hash = pointer && decoder.decode(pointer);
        if (!hash || !hashFormat.test(hash)) return respond("Invalid blob address", 400);

        const bytes = await store.get(`blobs/${hash}`);
        if (!bytes) return respond("Blob missing", 404);
        if (bytes.byteLength > maxMessageBytes) return respond("Index message too large", 413);
        const manifestKey = `${prefix}${id}/manifest`;
        let key = manifestKey;
        let message;
        try {
          message = decode(decoder.decode(bytes));
          if (!entry) {
            if (message.type !== "manifest" || message.id !== id) throw new Error("wrong_manifest");
            await verifyAdmin(message, authority);
          } else {
            const priorManifest = await indexedBlob(store, manifestKey);
            if (!priorManifest) return respond("Index the manifest first", 409);
            const state = await ManifestState.create(decode(decoder.decode(priorManifest)), authority);
            if (entry === "lifecycle") {
              if (message.type !== "lifecycle" || message.manifest_id !== id) throw new Error("wrong_lifecycle");
              await verifyAdmin(message, authority);
              key = `${prefix}${id}/lifecycle-${message.revision}-${message.status}`;
            } else {
              if (message.chunk_index !== Number(entry)) throw new Error("wrong_chunk");
              state.acceptResult(message);
              if (state.manifest.workload === "tactical_self_play" &&
                  !await store.has(`blobs/${message.digest}`)) {
                return respond("Experience blob missing", 409);
              }
              key = `${prefix}${id}/chunks/${entry}`;
            }
          }
        } catch (error) {
          return respond(String(error), 400);
        }

        if (!await store.create(key, pointer) && entry !== "lifecycle") {
          const existing = decode(decoder.decode(await indexedBlob(store, key)));
          if (!equivalent(message, existing)) return respond("Index conflict", 409);
        }
        return respond(null, 204);
      }
    }
    return respond("Method or route unavailable", 405);
  } catch (error) {
    console.error("Swarm durability:", error);
    return respond("Storage unavailable", 503);
  }
}

export function r2Store(bucket) {
  if (!bucket) return null;
  return {
    async has(key) { return Boolean(await bucket.head(key)); },
    async get(key) {
      const object = await bucket.get(key);
      return object && new Uint8Array(await object.arrayBuffer());
    },
    async create(key, bytes) {
      const onlyIf = new Headers({ "If-None-Match": "*" });
      const customMetadata = key.startsWith("rooms/") ? { hash: decoder.decode(bytes) } : undefined;
      return Boolean(await bucket.put(key, bytes, { onlyIf, customMetadata }));
    },
    async list(prefix) {
      const entries = [];
      let cursor;
      do {
        const page = await bucket.list({ prefix, cursor, include: ["customMetadata"] });
        entries.push(...page.objects.map(({ key, customMetadata }) =>
          [key.slice(prefix.length), customMetadata.hash]));
        cursor = page.truncated ? page.cursor : undefined;
      } while (cursor);
      return entries;
    },
  };
}
