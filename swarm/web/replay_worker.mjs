import { campaignPlaybackPayload, readCampaignExperience } from "./campaign_experience.mjs";
import { runCanonicalCampaign } from "./campaign_rollout.mjs";
import { playbackRustCampaign } from "./rust_engine.mjs";

self.onmessage = async ({ data }) => {
  const { id, mode, bytes, manifest, result, seed, engineVersion, expectedWasmSha256 } = data;
  try {
    const rawBytes = bytes instanceof ArrayBuffer ? new Uint8Array(bytes) : bytes;
    const episode = await readCampaignExperience(rawBytes, manifest, result);
    const { ascension = 0, phase, character, width, heads, layers } = manifest;
    const evaluation = phase === "eval";

    if (mode === "verify") {
      const raw = await runCanonicalCampaign(seed, manifest.simulations, {
        ascension,
        evaluation,
        character,
        width,
        heads,
        layers,
        engineVersion,
        expectedWasmSha256,
        modelBytes: data.modelBytes,
      });
      if (raw !== episode.raw) {
        self.postMessage({ id, trace: { error: "Replay did not match the recorded campaign experience." } });
        return;
      }
    }

    const start = performance.now();
    const trace = await playbackRustCampaign({
      seed,
      character,
      ascension,
      payload: campaignPlaybackPayload(episode),
    }, { version: engineVersion, expectedWasmSha256 });
    const verification = mode === "verify" ? "experience_record" : "recorded_actions";
    self.postMessage({ id, trace: trace.error ? trace : { ...trace, verification },
      elapsedMs: performance.now() - start, hookName: "playback" });
  } catch (error) {
    self.postMessage({ id, error: error.stack ?? String(error) });
  }
};
