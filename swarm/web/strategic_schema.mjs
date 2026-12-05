import { strategicVocabulary } from "./strategic_vocabulary.mjs";
import { tacticalSchema } from "./tactical_schema.mjs";

export const strategicSchema = {
  ...tacticalSchema,
  vocabulary: strategicVocabulary,
  weights: tacticalSchema.weights.map(({ name, shape }) => ({
    name: name.replace(/^combat_value\./, "run_value."),
    shape: name === "mechanics_tags.kernel" ? [Object.keys(strategicVocabulary).length + 2, shape[1]] : shape,
  })),
};
