import { sha256 } from "./blobs.mjs";
import { readCampaignExperience } from "./campaign_experience.mjs";
import { runCampaign } from "./campaign_rollout.mjs";
import { playbackRustCampaign } from "./rust_engine.mjs";

self.onmessage = async ({ data }) => {
  const { id, mode, bytes, manifest, result, seed, engineVersion, expectedWasmSha256 } = data;
  try {
    const rawBytes = bytes instanceof ArrayBuffer ? new Uint8Array(bytes) : bytes;
    const episode = await readCampaignExperience(rawBytes, manifest, result);
    const { ascension = 0, phase, character, width, heads, layers } = manifest;
    const evaluation = phase === "eval";

    if (mode === "verify") {
      const expected = await sha256(new TextEncoder().encode(episode.raw));
      const { trace } = await runCampaign(seed, manifest.simulations, {
        digest: expected,
        ascension,
        evaluation,
        character,
        width,
        heads,
        layers,
        engineVersion,
        expectedWasmSha256,
        modelBytes: data.modelBytes,
        onFloor: (floor) => self.postMessage({ id, floor }),
      });
      self.postMessage({ id, trace });
      return;
    }

    const strategic = episode.summary.truncated ? episode.strategic : episode.strategic.map((row) => row[1]);
    const combats = episode.tactical.map((combat) => combat.selected ?? combat.frames.map((row) => row[2]));
    const start = performance.now();
    const trace = await playbackRustCampaign({
      seed,
      character,
      ascension,
      payload: [strategic, combats, episode.summary, episode.diagnostics],
    }, { version: engineVersion, expectedWasmSha256 });
    self.postMessage({ id, trace, elapsedMs: performance.now() - start, hookName: "playback" });
  } catch (error) {
    self.postMessage({ id, error: error.stack ?? String(error) });
  }
};
