import { TacticalShardPool } from "./tactical_shards.mjs";
import { trainCampaign } from "./train_worker.mjs";

self.onmessage = async ({ data }) => {
  let pool;
  try {
    await trainCampaign(data, (trainer, examples, seed) => {
      if (!data.tacticalShards) return trainer.epoch(examples, seed, data.batchSize);
      pool ??= new TacticalShardPool(data.tacticalShards, trainer, examples.dictionaryEntries);
      return pool.epoch(trainer, examples, seed, data.batchSize);
    });
  } finally {
    pool?.close();
  }
};
