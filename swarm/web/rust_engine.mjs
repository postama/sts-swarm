import init, { playback_campaign, run_campaign, warmup_catalog } from "./rust_wasm/spire_wasm.js";

let ready;

export async function ensureRustEngine() {
  if (!ready) {
    ready = (async () => {
      await init();
      warmup_catalog();
    })();
  }
  await ready;
}

export async function runRustCampaign(config, modelBytes) {
  await ensureRustEngine();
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

export async function playbackRustCampaign({ seed, character = "all", ascension = 0, payload }) {
  await ensureRustEngine();
  const payloadJson = typeof payload === "string" ? payload : JSON.stringify(payload);
  const start = performance.now();
  try {
    return JSON.parse(playback_campaign(BigInt(seed), character, ascension, payloadJson));
  } finally {
    globalThis.__spireRustEngineHook?.("playback", performance.now() - start);
  }
}
