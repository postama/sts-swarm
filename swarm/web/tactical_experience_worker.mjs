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
    const hasRevision = typeof revision === "string" && revision.length > 0;
    const suppliedModelBytes = modelBytes instanceof ArrayBuffer ? new Uint8Array(modelBytes) : modelBytes;
    const nextModelBytes = suppliedModelBytes ??
      (hasRevision && loadedRevision === revision ? cachedModelBytes : undefined);
    if (!nextModelBytes) throw new Error(`Missing model bytes for revision ${revision ?? ""}`);
    const { episode, summary } = await runCampaign(seed + index, simulations, {
      ascension, evaluation: phase === "eval", character, width, heads, layers,
      engineVersion, expectedWasmSha256, modelBytes: nextModelBytes,
    });
    const bytes = encodeCampaignExperience(manifest, index, episode);
    if (hasRevision) {
      cachedModelBytes = nextModelBytes;
      loadedRevision = revision;
    } else {
      cachedModelBytes = undefined;
      loadedRevision = undefined;
    }
    self.postMessage({ bytes, summary, ...(hasRevision ? { modelRevision: revision } : {}) }, [bytes.buffer]);
  } catch (error) {
    self.postMessage({ error: error.stack ?? String(error) });
  }
};
