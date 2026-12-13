import { sha256 } from "./blobs.mjs";
import init, { playback_campaign, run_campaign, warmup_catalog } from "./rust_wasm/spire_wasm.js";

let ready;
let loadedWasmSha256;

export async function ensureRustEngine({ version, expectedWasmSha256 } = {}) {
  if (!ready) {
    const query = version ? `?v=${encodeURIComponent(version)}` : "";
    const wasmUrl = new URL(`./rust_wasm/spire_wasm_bg.wasm${query}`, import.meta.url);
    ready = (async () => {
      const response = await fetch(wasmUrl);
      if (!response.ok) {
        throw new Error(`Failed to fetch Rust WASM (${response.status}): ${wasmUrl.pathname}`);
      }
      const bytes = new Uint8Array(await response.arrayBuffer());
      const actualSha256 = await sha256(bytes);
      if (expectedWasmSha256 && actualSha256 !== expectedWasmSha256) {
        throw new Error("Worker engine differs from the deployment");
      }
      await init({ module_or_path: bytes });
      warmup_catalog();
      loadedWasmSha256 = actualSha256;
      return { wasmSha256: actualSha256 };
    })().catch((error) => {
      ready = undefined;
      loadedWasmSha256 = undefined;
      throw error;
    });
  }
  const info = await ready;
  if (expectedWasmSha256 && loadedWasmSha256 !== expectedWasmSha256) {
    throw new Error("Worker engine differs from the deployment");
  }
  return info;
}

export async function runRustCampaign(config, modelBytes, engineOptions) {
  await ensureRustEngine(engineOptions);
  const bytes = modelBytes instanceof ArrayBuffer ? new Uint8Array(modelBytes) : modelBytes;
  if (!(bytes instanceof Uint8Array) || bytes.byteLength === 0) {
    throw new Error("Missing SWC2 campaign model bytes for Rust WASM engine.");
  }
  const start = performance.now();
  try {
    return JSON.parse(run_campaign(JSON.stringify(config), bytes));
  } finally {
    globalThis.__spireRustEngineHook?.("campaign_segment", performance.now() - start);
  }
}

export async function playbackRustCampaign({ seed, character = "all", ascension = 0, payload }, engineOptions) {
  await ensureRustEngine(engineOptions);
  const payloadJson = typeof payload === "string" ? payload : JSON.stringify(payload);
  const start = performance.now();
  try {
    return JSON.parse(playback_campaign(BigInt(seed), character, ascension, payloadJson));
  } finally {
    globalThis.__spireRustEngineHook?.("playback", performance.now() - start);
  }
}
