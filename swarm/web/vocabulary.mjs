import vocabulary from "./vocabulary.json" with { type: "json" };

if (vocabulary.reserved?.pad !== 0 || vocabulary.reserved?.unk !== 1) {
  throw new Error("vocabulary.json must reserve PAD=0 and UNK=1");
}

function vocabularyMap(categories, name) {
  if (!Array.isArray(categories) || categories.some((category) => typeof category !== "string" || category.length === 0)) {
    throw new Error(`${name} vocabulary entries must be non-empty strings`);
  }
  if (new Set(categories).size !== categories.length) {
    throw new Error(`${name} vocabulary contains duplicate entries`);
  }
  return Object.fromEntries(categories.map((category, index) => [category, index + 2]));
}

export const tacticalVocabulary = vocabularyMap(vocabulary.tactical, "Tactical");
export const strategicVocabulary = vocabularyMap(vocabulary.strategic, "Strategic");
