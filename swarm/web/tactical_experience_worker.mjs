import { encodeCampaignExperience } from "./campaign_experience.mjs";
import { runCampaign } from "./campaign_rollout.mjs";
import { campaignSchemaFor, configureCampaignPredictor } from "./campaign_model.mjs";
let loadedRevision;
let schema;

self.onmessage = async ({ data: { manifest, index, modelBytes } }) => {
  try {
    const { model_revision: revision, start_seed: seed, simulations, ascension, phase, character } = manifest;
    if (loadedRevision !== revision || schema.width !== manifest.width ||
        schema.heads !== manifest.heads || schema.layers !== manifest.layers) {
      schema = campaignSchemaFor(manifest);
      configureCampaignPredictor(modelBytes, schema);
      loadedRevision = revision;
    }
    const { episode, summary } = await runCampaign(seed + index, simulations, {
      schema, ascension, evaluation: phase === "eval", character,
    });
    const bytes = encodeCampaignExperience(manifest, index, episode);
    self.postMessage({ bytes, summary }, [bytes.buffer]);
  } catch (error) {
    self.postMessage({ error: error.stack ?? String(error) });
  }
};
