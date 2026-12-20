import { sha256 } from "./blobs.mjs";
import { playbackRustCampaign, runRustCampaign } from "./rust_engine.mjs";

// Run a full Acts I-III campaign in a single Rust WASM call with in-WASM
// Float32 inference (no Popcorn VM slicing or JS<->WASM boundary crossings).
export async function runCampaign(seed, simulations, {
  digest = "", signal, onFloor, ascension = 0, evaluation = false, character = "all",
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
    throw new Error(`Self-play seed ${seed}: ${error}`, { cause: error });
  }
  signal?.throwIfAborted();

  const { raw, summary, diagnostics } = result;
  if (digest) {
    const actual = await sha256(new TextEncoder().encode(raw));
    signal?.throwIfAborted();
    if (actual !== digest) return { trace: { error: "Replay did not match the recorded campaign experience." } };
    const [, recordedSummary, strategic, tactical, , , recordedDiagnostics] = JSON.parse(raw);
    const strategicActions = recordedSummary.truncated ? strategic : strategic.map((row) => row[1]);
    const combatActions = tactical.map((combat) => combat.selected ?? combat.frames.map((row) => row[2]));
    const trace = await playbackRustCampaign({
      seed,
      character,
      ascension,
      payload: [strategicActions, combatActions, recordedSummary, recordedDiagnostics],
    }, engineOptions);
    signal?.throwIfAborted();
    if (trace.error) return { trace };
    if (onFloor) {
      for (const floor of trace.floors ?? []) {
        if (signal?.aborted) break;
        onFloor(floor);
        await new Promise((resolve) => setTimeout(resolve, 0));
      }
    }
    return { trace: { ...trace, verification: "experience_record" } };
  }

  const gzip = new Blob([raw]).stream().pipeThrough(new CompressionStream("gzip"));
  const bytes = new Uint8Array(await new Response(gzip).arrayBuffer());
  signal?.throwIfAborted();
  return { episode: bytes.toBase64(), summary, diagnostics };
}
