import { readFile } from "node:fs/promises";
import { gzipSync } from "node:zlib";
import { sha256 } from "./blobs.mjs";
import { encodeCampaignExperience } from "./campaign_experience.mjs";
import initWasm, { run_campaign, warmup_catalog } from "./rust_wasm/spire_wasm.js";

const wasmBytes = await readFile(new URL("./rust_wasm/spire_wasm_bg.wasm", import.meta.url));
await initWasm({ module_or_path: wasmBytes });
warmup_catalog();

export const defaultArch = { width: 16, heads: 2, layers: 1 };

export async function makeRoundChunks({ seriesId, round, rounds, startSeed, count, modelBytes,
  replayRounds = 3, character = "all", architecture = defaultArch, learningRate = 0.003 }) {
  const modelRevision = await sha256(modelBytes);
  const modelU8 = new Uint8Array(modelBytes);
  const manifest = {
    id: `${seriesId}:r${round}`,
    series_id: seriesId,
    round,
    rounds,
    phase: "train",
    workload: "campaign_self_play",
    chunk_size: 1,
    chunk_count: count,
    start_seed: startSeed,
    ascension: 0,
    character,
    simulations: 1,
    ...architecture,
    learning_rate: learningRate,
    tactical_replay_rounds: replayRounds,
    strategic_replay_rounds: 1,
    model_revision: modelRevision,
  };
  const chunks = [];
  for (let i = 0; i < count; i++) {
    const seed = startSeed + i;
    const { raw, summary } = JSON.parse(
      run_campaign(
        JSON.stringify({ seed, simulations: 1, ascension: 0, evaluation: false, character, ...architecture }),
        modelU8,
      ),
    );
    const gz = gzipSync(Buffer.from(raw, "utf8")).toString("base64");
    chunks.push({
      bytes: encodeCampaignExperience(manifest, i, gz),
      manifest,
      result: { chunk_index: i, summary },
      raw,
    });
  }
  return { manifest, chunks };
}
