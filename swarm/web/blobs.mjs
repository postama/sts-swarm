import { toHex } from "./protocol.mjs";

const decoder = new TextDecoder();

export async function sha256(bytes) {
  return toHex(await crypto.subtle.digest("SHA-256", bytes));
}

export async function readBlob(base, hash) {
  if (typeof hash !== "string" || !/^[0-9a-f]{64}$/.test(hash)) {
    throw new Error("Invalid blob address");
  }
  const response = await fetch(new URL(`/blobs/${hash}`, base), {
    signal: AbortSignal.timeout(60_000),
  });
  if (!response.ok) throw new Error(`Blob ${hash} returned HTTP ${response.status}`);
  const bytes = await response.arrayBuffer();
  if (await sha256(bytes) !== hash) throw new Error(`SHA-256 mismatch for blob ${hash}`);
  return bytes;
}

export async function modelBundle(base, revision) {
  const descriptor = decoder.decode(await readBlob(base, revision));
  const hashes = /^model\.onnx ([0-9a-f]{64})\nschema\.json ([0-9a-f]{64})\nparity_fixtures\.json ([0-9a-f]{64})\n$/.exec(descriptor);
  if (!hashes) throw new Error(`Invalid model descriptor ${revision}`);
  const [bytes, schema] = await Promise.all([
    readBlob(base, hashes[1]),
    readBlob(base, hashes[2]).then((bytes) => JSON.parse(decoder.decode(bytes))),
  ]);
  return { bytes, schema, fixturesHash: hashes[3] };
}
