import { encodeCampaignExperience } from "./campaign_experience.mjs";
import { runCampaign } from "./campaign_rollout.mjs";
import { campaignSchemaFor, configureCampaignPredictor } from "./campaign_model.mjs";
import { createBrowserPredictor } from "./browser_model.mjs";
import { tacticalSchemaFor } from "./tactical_schema.mjs";
import { createWorker } from "./worker_pool.mjs";

let loadedRevision;
let schema;

async function episode(seed, simulations, ascension, evaluation) {
  const { vm, diagnostics } = await createWorker();

  try {
    await vm.boot();
    await vm.call("spire_swarm_worker", ["tactical_configure", JSON.stringify(schema)]);
    return await vm.call("spire_swarm_worker", ["tactical_experience", seed, simulations, ascension, evaluation], { timeoutMs: 180_000 });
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
    const { id, model_revision: revision, start_seed: seed, chunk_size: count, simulations, ascension, phase, character } = manifest;
    const campaign = manifest.workload === "campaign_self_play";
    const evaluation = phase === "eval";
    if (loadedRevision !== revision || schema.width !== manifest.width ||
        schema.heads !== manifest.heads || schema.layers !== manifest.layers) {
      schema = campaign ? campaignSchemaFor(manifest) : tacticalSchemaFor(manifest);
      if (campaign) configureCampaignPredictor(modelBytes, schema);
      else globalThis.spireTacticalPredict = createBrowserPredictor(modelBytes, schema);
      loadedRevision = revision;
    }
    if (campaign) {
      const { episode, summary } = await runCampaign(seed + index, simulations, { schema, ascension, evaluation, character });
      const bytes = encodeCampaignExperience(manifest, index, episode);
      self.postMessage({ bytes, summary }, [bytes.buffer]);
      return;
    }

    const episodes = [];
    for (let offset = 0; offset < count; offset++) {
      episodes.push(await episode(seed + index * count + offset, simulations, ascension, evaluation));
    }

    // Preserve the canonical numeric encodings emitted by BEAM.
    const prefix = JSON.stringify([3, id, revision, index]).slice(0, -1);
    const bytes = new TextEncoder().encode(`${prefix},[${episodes.join(",")}]]`);
    self.postMessage({ bytes, summary: summarize(episodes) }, [bytes.buffer]);
  } catch (error) {
    self.postMessage({ error: error.stack ?? String(error) });
  }
};
