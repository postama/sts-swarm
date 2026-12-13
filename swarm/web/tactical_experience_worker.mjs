import { encodeCampaignExperience } from "./campaign_experience.mjs";
import { runCampaign } from "./campaign_rollout.mjs";
import { ensureRustEngine } from "./rust_engine.mjs";

let loadedRevision;
let cachedModelBytes;

self.onmessage = async ({ data }) => {
  try {
    const { engineVersion, expectedWasmSha256 } = data ?? {};
    if (data?.type === "attest") {
      const { wasmSha256 } = await ensureRustEngine({ version: engineVersion, expectedWasmSha256 });
      self.postMessage({ engineVersion, wasmSha256 });
      return;
    }
    const { manifest, index, modelBytes } = data;
    const {
      model_revision: revision, start_seed: seed, simulations, ascension, phase, character,
      width, heads, layers,
    } = manifest;
    if (loadedRevision !== revision || !cachedModelBytes) {
      cachedModelBytes = modelBytes instanceof ArrayBuffer ? new Uint8Array(modelBytes) : modelBytes;
      loadedRevision = revision;
    }
    const { episode, summary } = await runCampaign(seed + index, simulations, {
      ascension, evaluation: phase === "eval", character, width, heads, layers,
      engineVersion, expectedWasmSha256, modelBytes: cachedModelBytes,
    });
    const bytes = encodeCampaignExperience(manifest, index, episode);
    self.postMessage({ bytes, summary }, [bytes.buffer]);
  } catch (error) {
    self.postMessage({ error: error.stack ?? String(error) });
  }
};
