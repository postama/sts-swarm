import { toHex } from "./protocol.mjs";

const decoder = new TextDecoder();
export const bundledModel = "3f8552aa2ff32f4fc59814e93c815ee2593210a4a99edfa0bfcc215c2d6883cc";
export const bundledTrainingModel = "d035faee6beb481477d8a6b3626f376d31c70479b7c4b5e79d466ec44bcffc47";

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

async function modelFiles(base, revision, site) {
  const read = site && [bundledModel, bundledTrainingModel].includes(revision)
    ? (name, hash) => readVerified(new URL(`/models/${revision}/${name}`, site), hash)
    : (_name, hash) => readBlob(base, hash);
  const descriptor = decoder.decode(await read("descriptor.txt", revision));
  const hashes = /^model\.onnx ([0-9a-f]{64})\nschema\.json ([0-9a-f]{64})\nparity_fixtures\.json ([0-9a-f]{64})\n(?:weights\.bin ([0-9a-f]{64})\n)?$/.exec(descriptor);
  if (!hashes) throw new Error(`Invalid model descriptor ${revision}`);
  const [, onnx, schemaHash, fixturesHash, weightsHash] = hashes;
  return {
    onnx: () => read("model.onnx", onnx),
    schema: () => read("schema.json", schemaHash).then((bytes) => JSON.parse(decoder.decode(bytes))),
    weights: () => read("weights.bin", weightsHash),
    fixturesHash,
  };
}

export async function modelBundle(base, revision, site) {
  const files = await modelFiles(base, revision, site);
  const [bytes, schema] = await Promise.all([files.onnx(), files.schema()]);
  return { bytes, schema, fixturesHash: files.fixturesHash };
}

export async function bundledWeights(site) {
  const files = await modelFiles(undefined, bundledTrainingModel, site);
  const [bytes, schema] = await Promise.all([
    files.weights(),
    files.schema(),
  ]);
  return { bytes, schema };
}

let schemaRequest;
export function bundledTacticalSchema(site) {
  return schemaRequest ??= modelFiles(undefined, bundledTrainingModel, site)
    .then((files) => files.schema()).catch((error) => {
      schemaRequest = undefined;
      throw error;
    });
}
