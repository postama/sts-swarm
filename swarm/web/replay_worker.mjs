import { runCampaign } from "./campaign_rollout.mjs";
import { playbackRustCampaign } from "./rust_engine.mjs";

self.onmessage = async ({ data }) => {
  const { id, mode } = data;
  try {
    if (mode === "verify") {
      const {
        seed, simulations, digest, ascension, evaluation, character,
        width, heads, layers, modelBytes,
      } = data;
      const { trace } = await runCampaign(seed, simulations, {
        digest,
        ascension,
        evaluation,
        character,
        width,
        heads,
        layers,
        modelBytes,
        onFloor: (floor) => self.postMessage({ id, floor }),
      });
      self.postMessage({ id, trace });
      return;
    }
    const { seed, character, ascension, payload } = data;
    const start = performance.now();
    const trace = await playbackRustCampaign({ seed, character, ascension, payload });
    self.postMessage({ id, trace, elapsedMs: performance.now() - start, hookName: "playback" });
  } catch (error) {
    self.postMessage({ id, error: error.stack ?? String(error) });
  }
};
