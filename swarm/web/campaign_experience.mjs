const encoder = new TextEncoder();
const decoder = new TextDecoder();
const maximumDecodedBytes = 64 * 1024 * 1024;

export function encodeCampaignExperience(manifest, index, episode) {
  // The simulator emits the compressed bytes so duplicate work has the same
  // content address even when browser gzip implementations differ.
  return encoder.encode(JSON.stringify([3, manifest.id, manifest.model_revision, index, episode]));
}

async function inflate(episode) {
  const stream = new Blob([Uint8Array.fromBase64(episode)]).stream().pipeThrough(new DecompressionStream("gzip"));
  const reader = stream.getReader();
  let size = 0;
  const parts = [];
  try {
    for (;;) {
      const { value, done } = await reader.read();
      if (done) break;
      size += value.byteLength;
      if (size > maximumDecodedBytes) throw new Error("Campaign experience exceeds the decoded size limit");
      parts.push(value);
    }
  } finally {
    await reader.cancel();
  }
  return decoder.decode(await new Blob(parts).arrayBuffer());
}

export async function readCampaignExperience(bytes, manifest, result) {
  const [version, id, revision, index, episode] = JSON.parse(decoder.decode(bytes));
  if (version !== 3 || id !== manifest.id || revision !== manifest.model_revision ||
      index !== result.chunk_index || manifest.chunk_size !== 1 || typeof episode !== "string") {
    throw new Error("Campaign experience does not match the completed chunk");
  }
  const raw = await inflate(episode);
  const [seed, summary, strategic, tactical, dictionary] = JSON.parse(raw);
  if (seed !== manifest.start_seed + index || !Array.isArray(strategic) || !Array.isArray(tactical) || !Array.isArray(dictionary) ||
      !Object.entries(result.summary).every(([key, value]) => summary[key] === value)) {
    throw new Error("Campaign episode does not match the reported seed or summary");
  }
  return { raw, seed, summary, strategic, tactical, dictionary };
}
