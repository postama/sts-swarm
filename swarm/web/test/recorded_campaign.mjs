import { readFile } from "node:fs/promises";
import { gzipSync } from "node:zlib";
import { sha256 } from "../blobs.mjs";
import { encodeCampaignExperience } from "../campaign_experience.mjs";
import initWasm, { run_campaign, warmup_catalog } from "../rust_wasm/spire_wasm.js";

export async function initRecordedCampaigns() {
  const wasmBytes = await readFile(new URL("../rust_wasm/spire_wasm_bg.wasm", import.meta.url));
  await initWasm({ module_or_path: wasmBytes });
  warmup_catalog();
}

export function generateRealEpisode(seed, modelBytes, { evaluation = true, simulations = 2, character = "all", ascension = 0 } = {}) {
  const result = JSON.parse(run_campaign(JSON.stringify({
    seed,
    simulations,
    ascension,
    evaluation,
    character,
    width: 16,
    layers: 1,
    heads: 2,
  }), modelBytes));
  const gzipped = new Uint8Array(gzipSync(Buffer.from(result.raw, "utf8")));
  return { episodeBase64: gzipped.toBase64(), summary: result.summary, raw: result.raw };
}

export async function packEpisodeBlob(manifest, chunkIndex, episodeBase64) {
  const bytes = encodeCampaignExperience(manifest, chunkIndex, episodeBase64);
  const digest = await sha256(bytes);
  return { digest, base64: bytes.toBase64() };
}
