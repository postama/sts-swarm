import { toHex } from "./protocol.mjs";

const decoder = new TextDecoder();
export const bundledModel = "3f8552aa2ff32f4fc59814e93c815ee2593210a4a99edfa0bfcc215c2d6883cc";

export async function sha256(bytes) {
  return toHex(await crypto.subtle.digest("SHA-256", bytes));
}

export async function readBlob(base, hash) {
  if (typeof hash !== "string" || !/^[0-9a-f]{64}$/.test(hash)) {
    throw new Error("Invalid blob address");
  }
  return readVerified(new URL(`/blobs/${hash}`, base), hash);
}

async function readVerified(url, hash) {
  const response = await fetch(url, {
    signal: AbortSignal.timeout(60_000),
  });
  if (!response.ok) throw new Error(`Blob ${hash} returned HTTP ${response.status}`);
  const bytes = await response.arrayBuffer();
  if (await sha256(bytes) !== hash) throw new Error(`SHA-256 mismatch for blob ${hash}`);
  return bytes;
}

export async function modelBundle(base, revision, site) {
  const read = site && revision === bundledModel
    ? (name, hash) => readVerified(new URL(`/models/${revision}/${name}`, site), hash)
    : (_name, hash) => readBlob(base, hash);
  const descriptor = decoder.decode(await read("descriptor.txt", revision));
  const hashes = /^model\.onnx ([0-9a-f]{64})\nschema\.json ([0-9a-f]{64})\nparity_fixtures\.json ([0-9a-f]{64})\n$/.exec(descriptor);
  if (!hashes) throw new Error(`Invalid model descriptor ${revision}`);
  const [bytes, schema] = await Promise.all([
    read("model.onnx", hashes[1]),
    read("schema.json", hashes[2]).then((bytes) => JSON.parse(decoder.decode(bytes))),
  ]);
  return { bytes, schema, fixturesHash: hashes[3] };
}
