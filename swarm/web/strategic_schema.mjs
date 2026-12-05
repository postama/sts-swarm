import { strategicVocabulary } from "./strategic_vocabulary.mjs";
import { modelWeights, tacticalSchema } from "./tactical_schema.mjs";

export const strategicSchema = {
  ...tacticalSchema,
  width: 12,
  heads: 2,
  layers: 1,
  vocab_size: Object.keys(strategicVocabulary).length + 2,
  vocabulary: strategicVocabulary,
  outputs: {
    policy_logits: tacticalSchema.outputs.policy_logits,
    run_value: tacticalSchema.outputs.combat_value,
  },
};
strategicSchema.weights = modelWeights(strategicSchema, "run_value");
