import { runRustCampaign } from "./rust_engine.mjs";

// Run a full Acts I-III campaign in a single Rust WASM call with in-WASM
// Float32 inference (no Popcorn VM slicing or JS<->WASM boundary crossings).
async function rollout(seed, simulations, {
  signal, ascension = 0, evaluation = false, character = "all",
  width, heads, layers, engineVersion, expectedWasmSha256,
  modelBytes = globalThis.spireCampaignModelBytes,
} = {}) {
  signal?.throwIfAborted();
  const engineOptions = { version: engineVersion, expectedWasmSha256 };
  let result;
  try {
    const config = { seed, simulations, ascension, evaluation, character };
    if (width != null) config.width = width;
    if (heads != null) config.heads = heads;
    if (layers != null) config.layers = layers;
    result = await runRustCampaign(config, modelBytes, engineOptions);
  } catch (error) {
    signal?.throwIfAborted();
    throw new Error(`Campaign seed ${seed}: ${error}`, { cause: error });
  }
  signal?.throwIfAborted();

  return result;
}

export async function runCampaign(seed, simulations, options = {}) {
  const { raw, summary, diagnostics } = await rollout(seed, simulations, options);
  const gzip = new Blob([raw]).stream().pipeThrough(new CompressionStream("gzip"));
  const bytes = new Uint8Array(await new Response(gzip).arrayBuffer());
  options.signal?.throwIfAborted();
  return { episode: bytes.toBase64(), summary, diagnostics };
}

export async function runCanonicalCampaign(seed, simulations, options = {}) {
  const { raw } = await rollout(seed, simulations, options);
  return raw;
}
