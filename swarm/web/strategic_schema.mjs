import { strategicVocabulary } from "./strategic_vocabulary.mjs";
import { modelWeights, tacticalSchema } from "./tactical_schema.mjs";

const structure = {
  ...tacticalSchema,
  vocab_size: Object.keys(strategicVocabulary).length + 2,
  vocabulary: strategicVocabulary,
  outputs: {
    policy_logits: tacticalSchema.outputs.policy_logits,
    run_value: tacticalSchema.outputs.combat_value,
  },
};
export function strategicSchemaFor({ width, heads, layers }) {
  const schema = { ...structure, width, heads, layers };
  return { ...schema, weights: modelWeights(schema, "run_value") };
}

export const strategicSchema = strategicSchemaFor({ width: 12, heads: 2, layers: 1 });
