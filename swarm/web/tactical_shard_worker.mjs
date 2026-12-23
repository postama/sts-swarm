import { tacticalShardGradient } from "./tactical_shards.mjs";
import { TacticalTrainer } from "./tactical_trainer.mjs";

let schema, dictionaryEntries, trainer;

self.onmessage = ({ data }) => {
  try {
    if (data.schema) {
      ({ schema, dictionaryEntries } = data);
      return;
    }
    trainer ??= new TacticalTrainer(schema, data.weights);
    trainer.weights.set(data.weights);
    const result = tacticalShardGradient(trainer, data.frames, dictionaryEntries);
    self.postMessage(result, [result.gradient.buffer]);
  } catch (error) {
    self.postMessage({ error: error.message });
  }
};
