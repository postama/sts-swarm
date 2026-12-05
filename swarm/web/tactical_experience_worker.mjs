import { strategicSchema } from "./strategic_schema.mjs";
import { encodeCampaignExperience } from "./campaign_experience.mjs";
import { runCampaign } from "./campaign_rollout.mjs";
import { configureCampaignPredictor } from "./campaign_model.mjs";
import { createBrowserPredictor } from "./browser_model.mjs";
import { tacticalSchema } from "./tactical_schema.mjs";
import { createWorker } from "./worker_pool.mjs";

let loadedRevision;

async function episode(seed, simulations) {
  const { vm, diagnostics } = await createWorker();

  try {
    await vm.boot();
    await vm.call("spire_swarm_worker", ["tactical_configure", JSON.stringify({ ...tacticalSchema, strategic: strategicSchema })]);
    return await vm.call("spire_swarm_worker", ["tactical_experience", seed, simulations], { timeoutMs: 180_000 });
  } catch (error) {
    throw new Error(`Self-play seed ${seed}: ${error}${diagnostics()}`, { cause: error });
  } finally {
    vm.deinit();
  }
}

function summarize(episodes) {
  const summary = {
    count: episodes.length, wins: 0, losses: 0, truncated: 0,
    hp: 0, decisions: 0, act_ii: 0, act_iii: 0,
  };

  for (const json of episodes) {
    const [, hp, decisions, outcome] = JSON.parse(json);
    summary[outcome === null ? "truncated" : outcome[0] === 1 ? "wins" : "losses"]++;
    summary.hp += hp;
    summary.decisions += decisions;
  }
  return summary;
}

self.onmessage = async ({ data: { manifest, index, modelBytes } }) => {
  try {
    const { id, model_revision: revision, start_seed: seed, chunk_size: count, simulations } = manifest;
    const campaign = manifest.workload === "campaign_self_play";
    if (loadedRevision !== revision) {
      if (campaign) configureCampaignPredictor(modelBytes);
      else globalThis.spireTacticalPredict = createBrowserPredictor(modelBytes);
      loadedRevision = revision;
    }
    if (campaign) {
      const { episode, summary } = await runCampaign(seed + index, simulations);
      const bytes = encodeCampaignExperience(manifest, index, episode);
      self.postMessage({ bytes, summary }, [bytes.buffer]);
      return;
    }

    const episodes = [];
    for (let offset = 0; offset < count; offset++) {
      episodes.push(await episode(seed + index * count + offset, simulations));
    }

    // Preserve the canonical numeric encodings emitted by BEAM.
    const prefix = JSON.stringify([2, id, revision, index]).slice(0, -1);
    const bytes = new TextEncoder().encode(`${prefix},[${episodes.join(",")}]]`);
    self.postMessage({ bytes, summary: summarize(episodes) }, [bytes.buffer]);
  } catch (error) {
    self.postMessage({ error: error.stack ?? String(error) });
  }
};
