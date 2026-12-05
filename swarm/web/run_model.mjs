import { bundledTacticalSchema, modelBundle } from "./blobs.mjs";
import { decodeBrowserModel } from "./browser_model.mjs";
import { createTacticalModel } from "./model_runtime.mjs";
import { createArrayTacticalModel } from "./tactical_trainer.mjs";

export async function openRunModel(base, manifest, provider, modelBytes) {
  if (manifest.round) {
    const schema = await bundledTacticalSchema(location.origin);
    const { weights } = decodeBrowserModel(modelBytes, schema);
    return { schema, model: createArrayTacticalModel(weights.buffer, schema) };
  }
  const { bytes, schema } = await modelBundle(base, manifest.model_revision, location.origin);
  return { schema, model: await createTacticalModel(bytes, schema, provider) };
}
